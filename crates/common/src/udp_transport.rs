use std::net::{SocketAddr, ToSocketAddrs};

use tokio::net::UdpSocket;

use crate::transport::{Transport, TransportError};

pub struct UdpTransport {
    socket: UdpSocket,
}

impl UdpTransport {
    /// Connects the UDP socket to the first IPv4 address `addr` resolves to.
    ///
    /// # Errors
    ///
    /// Returns an error if connecting the socket fails.
    ///
    /// # Panics
    ///
    /// Panics if `addr` cannot be resolved to an IPv4 address.
    pub async fn connect(&self, addr: &str) -> Result<(), TransportError> {
        let mut addr = addr.to_socket_addrs().expect("Invalid server address");
        let addr = addr
            .find(std::net::SocketAddr::is_ipv4)
            .expect("Invalid server address");

        match self.socket.connect(addr).await {
            Ok(val) => val,
            Err(err) => {
                return Err(TransportError::UDP(err));
            }
        }

        Ok(())
    }

    /// Binds a UDP socket to `addr`.
    ///
    /// # Errors
    ///
    /// Returns an error if the socket cannot be bound.
    pub async fn bind(addr: &str) -> Result<Self, TransportError> {
        let socket = match tokio::net::UdpSocket::bind(addr).await {
            Ok(val) => val,
            Err(err) => {
                return Err(TransportError::UDP(err));
            }
        };
        Ok(UdpTransport { socket })
    }
}

impl Transport for UdpTransport {
    async fn send(&mut self, buf: &[u8], addr: Option<&SocketAddr>) -> tokio::io::Result<usize> {
        if let Some(addr) = addr {
            self.socket.send_to(buf, addr).await
        } else {
            self.socket.send(buf).await
        }
    }

    async fn recv(&mut self, buf: &mut [u8]) -> tokio::io::Result<(usize, SocketAddr)> {
        self.socket.recv_from(buf).await
    }
}
