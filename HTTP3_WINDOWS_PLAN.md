# Windows HTTP/3 implementation plan

1. Package a supported, architecture-matched user-mode MsQuic library with
   the Windows deployment. Load the application API with `MsQuicOpenVersion`
   and check the supported API version before publishing an HTTP/3 endpoint.
   Windows 11 and Windows Server 2022 ship the kernel driver. A user-mode
   application deploys its own `msquic.dll`. Start with the Schannel build and
   1-RTT only. [MsQuic platform support](https://github.com/microsoft/msquic/blob/main/docs/Platforms.md)
2. Bind a UDP listener with ALPN `h3` and add a QUIC connection and stream
   adapter alongside the TCP adapter. Model MsQuic callbacks, stream resets,
   half-closes, flow control, and completion ownership independently of TCP
   `NativeConnection`. Let MsQuic own TLS 1.3 and the certificate handshake.
3. Build HTTP/3 framing and the control streams required for SETTINGS and
   connection shutdown. Keep QPACK separate from the HTTP/2 HPACK codec.
   Start with zero dynamic-table capacity, then add dynamic tables with
   explicit bounds for blocked streams and decoded header bytes. Both
   compression formats operate on headers and require no cryptographic primitive.
4. Reuse request dispatch and response preparation once HTTP/3 pseudo-fields
   and message framing pass validation. Bound queued request and response
   bytes per stream and connection. Advertise `Alt-Svc` over HTTPS once the
   QUIC listener is ready and remove it when the listener stops.
5. Verify interoperability on Windows ARM64 and x64 with an independent
   HTTP/3 client. Exercise packet loss, concurrent streams, reset and shutdown,
   ALPN, certificate validation, flow-control exhaustion, and fallback from
   HTTP/3 to HTTP/2 or HTTP/1.1. Keep the TCP regression suite as a separate gate.

This work is planned. The current Windows runtime serves HTTP over TCP.
