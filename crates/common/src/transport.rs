use serde::Serialize;
use std::net::SocketAddr;
use thiserror::Error;

use crate::noise_session::NoiseSession;
pub use crate::udp_transport::UdpTransport;
pub use crate::ws_transport::WebSocketTransport;

#[derive(Debug, Error)]
pub enum TransportError {
    #[error("UDP error: {0}")]
    UDP(#[from] tokio::io::Error),
    #[error("Websocket error: {0}")]
    WebSocket(#[source] Box<tungstenite::Error>),
}

impl From<tungstenite::Error> for TransportError {
    fn from(err: tungstenite::Error) -> Self {
        TransportError::WebSocket(Box::new(err))
    }
}

#[derive(Debug, Serialize, Clone)]
#[repr(C)]
pub enum TransportMode {
    UDP = 0,
    WebSocket,
}

impl TransportMode {
    pub fn from_string(mode: &str) -> Option<TransportMode> {
        match mode.trim().to_lowercase().as_str() {
            "udp" => Some(TransportMode::UDP),
            "ws" | "websocket" => Some(TransportMode::WebSocket),
            _ => None,
        }
    }

    pub fn as_string(&self) -> String {
        match self {
            TransportMode::UDP => "udp".to_string(),
            TransportMode::WebSocket => "websocket".to_string(),
        }
    }
}

pub trait Transport: Sized {
    fn send(
        &mut self,
        buf: &[u8],
        addr: Option<&SocketAddr>,
    ) -> impl std::future::Future<Output = tokio::io::Result<usize>> + Send;
    fn recv(
        &mut self,
        buf: &mut [u8],
    ) -> impl std::future::Future<Output = tokio::io::Result<(usize, SocketAddr)>> + Send;
}

pub enum AnyTransport {
    WebSocket(WebSocketTransport),
    Udp(UdpTransport),
    EncryptedWebSocket(EncryptedTransport<WebSocketTransport>),
    EncryptedUdp(EncryptedTransport<UdpTransport>),
}

impl Transport for AnyTransport {
    async fn send(&mut self, buf: &[u8], addr: Option<&SocketAddr>) -> tokio::io::Result<usize> {
        match self {
            AnyTransport::WebSocket(ws) => ws.send(buf, addr).await,
            AnyTransport::Udp(udp) => udp.send(buf, addr).await,
            AnyTransport::EncryptedWebSocket(enc_ws) => enc_ws.send(buf, addr).await,
            AnyTransport::EncryptedUdp(enc_udp) => enc_udp.send(buf, addr).await,
        }
    }

    async fn recv(&mut self, buf: &mut [u8]) -> tokio::io::Result<(usize, SocketAddr)> {
        match self {
            AnyTransport::WebSocket(ws) => ws.recv(buf).await,
            AnyTransport::Udp(udp) => udp.recv(buf).await,
            AnyTransport::EncryptedWebSocket(enc_ws) => enc_ws.recv(buf).await,
            AnyTransport::EncryptedUdp(enc_udp) => enc_udp.recv(buf).await,
        }
    }
}

pub struct EncryptedTransport<T: Transport> {
    inner: T,
    noise_session: Option<NoiseSession>,
}

impl<T: Transport> EncryptedTransport<T> {
    pub fn new(transport: T) -> Self {
        Self {
            inner: transport,
            noise_session: None,
        }
    }

    pub fn with_noise_session(transport: T, session: NoiseSession) -> Self {
        Self {
            inner: transport,
            noise_session: Some(session),
        }
    }

    pub fn set_noise_session(&mut self, session: NoiseSession) {
        self.noise_session = Some(session);
    }

    pub fn is_encrypted(&self) -> bool {
        self.noise_session.is_some()
    }
}

impl<T: Transport + Send> Transport for EncryptedTransport<T> {
    async fn send(&mut self, buf: &[u8], addr: Option<&SocketAddr>) -> tokio::io::Result<usize> {
        let noise_session = self.noise_session.as_ref().ok_or_else(|| {
            tokio::io::Error::new(
                tokio::io::ErrorKind::NotConnected,
                "No noise session established - encryption required",
            )
        })?;
        let encrypted = noise_session
            .encrypt(buf)
            .await
            .map_err(|e| tokio::io::Error::other(e.to_string()))?;
        self.inner.send(&encrypted, addr).await
    }

    async fn recv(&mut self, buf: &mut [u8]) -> tokio::io::Result<(usize, SocketAddr)> {
        let (amt, addr) = self.inner.recv(buf).await?;

        let noise_session = self.noise_session.as_ref().ok_or_else(|| {
            tokio::io::Error::new(
                tokio::io::ErrorKind::NotConnected,
                "No noise session established - encryption required",
            )
        })?;
        let decrypted = noise_session
            .decrypt(&buf[..amt])
            .await
            .map_err(|e| tokio::io::Error::other(e.to_string()))?;

        let len = decrypted.len().min(buf.len());
        buf[..len].copy_from_slice(&decrypted[..len]);
        Ok((len, addr))
    }
}
