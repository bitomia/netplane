use futures_util::stream::{SplitSink, SplitStream};
use futures_util::{Future, SinkExt, StreamExt};
use std::net::SocketAddr;
use std::sync::Arc;
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::Mutex;
use tokio_tungstenite::accept_async;
use tokio_tungstenite::{
    MaybeTlsStream, WebSocketStream, connect_async, tungstenite::protocol::Message,
};
use tracing::error;
use tungstenite::Bytes;

use crate::transport::{Transport, TransportError};

#[derive(Clone)]
pub struct WebSocketTransport {
    write: Arc<Mutex<SplitSink<WebSocketStream<MaybeTlsStream<TcpStream>>, Message>>>,
    read: Arc<Mutex<SplitStream<WebSocketStream<MaybeTlsStream<TcpStream>>>>>,
}

impl WebSocketTransport {
    /// Opens a WebSocket connection to `addr`.
    ///
    /// # Errors
    ///
    /// Returns an error if the connection or the WebSocket handshake fails.
    pub async fn connect(addr: &str) -> Result<Self, TransportError> {
        let (ws_stream, _) = match connect_async(addr).await {
            Ok(val) => val,
            Err(err) => {
                return Err(TransportError::WebSocket(Box::new(err)));
            }
        };
        let (write, read) = ws_stream.split();
        Ok(WebSocketTransport {
            write: Arc::new(Mutex::new(write)),
            read: Arc::new(Mutex::new(read)),
        })
    }

    /// Listens on `addr` and calls `callback` for every accepted WebSocket
    /// connection.
    ///
    /// # Errors
    ///
    /// Returns an error if binding fails or if accepting a connection fails
    /// with a non-transient error.
    pub async fn bind<F, Fut>(addr: &str, callback: F) -> tokio::io::Result<()>
    where
        F: Fn(WebSocketTransport, SocketAddr) -> Fut + Send + Sync + 'static,
        Fut: Future<Output = ()> + Send + 'static,
    {
        let listener = TcpListener::bind(&addr).await?;
        let callback = Arc::new(callback);

        loop {
            match listener.accept().await {
                Ok((stream, addr)) => {
                    let callback = Arc::clone(&callback);
                    tokio::spawn(async move {
                        let ws_stream = match accept_async(MaybeTlsStream::Plain(stream)).await {
                            Ok(ws) => ws,
                            Err(e) => {
                                eprintln!("WebSocket handshake error: {e}");
                                return;
                            }
                        };

                        let (write, read) = ws_stream.split();
                        callback(
                            WebSocketTransport {
                                write: Arc::new(Mutex::new(write)),
                                read: Arc::new(Mutex::new(read)),
                            },
                            addr,
                        )
                        .await;
                    });
                }
                Err(err) => match err.kind() {
                    std::io::ErrorKind::ConnectionReset
                    | std::io::ErrorKind::ConnectionAborted
                    | std::io::ErrorKind::BrokenPipe => {
                        error!("Accept transient error: {}", err);
                    }
                    _ => {
                        error!("Accept failed: {}", err);
                        return Err(err);
                    }
                },
            }
        }
    }
}

impl Transport for WebSocketTransport {
    async fn send(&mut self, buf: &[u8], _addr: Option<&SocketAddr>) -> tokio::io::Result<usize> {
        let mut write = self.write.lock().await;

        match write
            .send(Message::Binary(Bytes::copy_from_slice(buf)))
            .await
        {
            Ok(()) => Ok(buf.len()),
            Err(e) => Err(std::io::Error::other(e.to_string())),
        }
    }

    async fn recv(&mut self, buf: &mut [u8]) -> tokio::io::Result<(usize, SocketAddr)> {
        let mut read = self.read.lock().await;

        if let Some(message) = read.next().await {
            match message {
                Ok(msg) => {
                    if let Message::Binary(msg) = msg {
                        let len = msg.len();
                        buf[..len].copy_from_slice(&msg);

                        Ok((len, "0.0.0.0:0".parse().unwrap()))
                    } else {
                        let len = msg.len();
                        buf[..len].copy_from_slice(msg.into_text().unwrap().as_bytes());
                        Ok((len, "0.0.0.0:0".parse().unwrap()))
                    }
                }
                Err(e) => {
                    eprintln!("Error processing message {e}");
                    Err(tokio::io::Error::other("Failed to handle received message"))
                }
            }
        } else {
            Err(tokio::io::Error::other("Failed to receive message"))
        }
    }
}
