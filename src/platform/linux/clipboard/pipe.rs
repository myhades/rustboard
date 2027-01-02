use super::Captured;
use anyhow::{Result, ensure};
use std::{
    fs::File,
    io::{Read, Write},
    os::fd::AsRawFd,
    time::{Duration, Instant},
};

const TIMEOUT: Duration = Duration::from_secs(5);

fn nonblocking(file: &File) -> Result<()> {
    let flags = unsafe { libc::fcntl(file.as_raw_fd(), libc::F_GETFL) };
    ensure!(
        flags >= 0
            && unsafe { libc::fcntl(file.as_raw_fd(), libc::F_SETFL, flags | libc::O_NONBLOCK) }
                == 0,
        "cannot configure clipboard pipe"
    );
    Ok(())
}

pub(super) struct Receiving {
    file: File,
    mime: &'static str,
    bytes: Vec<u8>,
    touched: Instant,
}
impl Receiving {
    pub fn new(file: File, mime: &'static str) -> Result<Self> {
        nonblocking(&file)?;
        Ok(Self {
            file,
            mime,
            bytes: Vec::new(),
            touched: Instant::now(),
        })
    }
    pub fn poll(&mut self) -> Result<Option<Captured>> {
        ensure!(self.touched.elapsed() < TIMEOUT, "clipboard read timed out");
        let mut buffer = [0u8; 65536];
        for _ in 0..16 {
            match self.file.read(&mut buffer) {
                Ok(0) => {
                    return super::capture(self.mime, std::mem::take(&mut self.bytes)).map(Some);
                }
                Ok(n) => {
                    ensure!(
                        self.bytes.len() + n
                            <= if self.mime.starts_with("image/") {
                                crate::app::image_file::MAX_IMAGE_BYTES
                            } else {
                                crate::core::MAX_TEXT
                            },
                        "clipboard data too large"
                    );
                    self.bytes.extend_from_slice(&buffer[..n]);
                    self.touched = Instant::now();
                }
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => break,
                Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
                Err(e) => return Err(e.into()),
            }
        }
        Ok(None)
    }
}

pub(super) struct Sending {
    file: File,
    bytes: super::Slot,
    offset: usize,
    touched: Instant,
}
impl Sending {
    pub fn new(file: File, bytes: super::Slot) -> Result<Self> {
        nonblocking(&file)?;
        Ok(Self {
            file,
            bytes,
            offset: 0,
            touched: Instant::now(),
        })
    }
    pub fn poll(&mut self) -> Result<bool> {
        ensure!(
            self.touched.elapsed() < TIMEOUT,
            "clipboard write timed out"
        );
        let Some(value) = self.bytes.get() else {
            return Ok(false);
        };
        let Some(bytes) = value else {
            anyhow::bail!("clipboard transfer cancelled");
        };
        match self.file.write(&bytes[self.offset..]) {
            Ok(n) => {
                self.offset += n;
                self.touched = Instant::now();
            }
            Err(e)
                if matches!(
                    e.kind(),
                    std::io::ErrorKind::WouldBlock | std::io::ErrorKind::Interrupted
                ) => {}
            Err(e) => return Err(e.into()),
        }
        Ok(self.offset == bytes.len())
    }
}

#[cfg(test)]
mod tests {
    use super::super::{Bytes, Pending};
    use super::*;
    use crate::core::{ClipboardKind, engine::Preparation};
    use std::{
        os::{fd::OwnedFd, unix::net::UnixStream},
        sync::Arc,
    };

    #[test]
    fn early_transfer_waits_for_its_mime_or_fails_without_writing() {
        for (kind, mime) in [
            (ClipboardKind::Text, "UTF8_STRING"),
            (ClipboardKind::Image, "image/png"),
            (ClipboardKind::Image, "image/jpeg"),
            (ClipboardKind::Files, "text/uri-list"),
            (ClipboardKind::Files, "x-special/gnome-copied-files"),
        ] {
            let pending = Pending::new(Preparation {
                device: "peer".into(),
                sequence: 1,
                kind,
                started: Instant::now(),
            });
            let (mut reader, writer) = UnixStream::pair().unwrap();
            let mut send = Sending::new(
                File::from(OwnedFd::from(writer)),
                pending.formats[mime].clone(),
            )
            .unwrap();
            assert!(!send.poll().unwrap());
            pending.resolve(&Bytes::from([(mime.into(), Arc::new(b"ready".to_vec()))]));
            drop(pending);
            assert!(send.poll().unwrap());
            let mut bytes = [0; 5];
            reader.read_exact(&mut bytes).unwrap();
            assert_eq!(&bytes, b"ready");
        }
        let pending = Pending::new(Preparation {
            device: "peer".into(),
            sequence: 2,
            kind: ClipboardKind::Text,
            started: Instant::now(),
        });
        let (reader, writer) = UnixStream::pair().unwrap();
        let mut send = Sending::new(
            File::from(OwnedFd::from(writer)),
            pending.formats["text/plain"].clone(),
        )
        .unwrap();
        send.touched -= TIMEOUT;
        assert!(send.poll().is_err());
        send.touched = Instant::now();
        drop(pending);
        assert!(send.poll().is_err());
        drop(send);
        assert_eq!(reader.take(1).read(&mut [0]).unwrap(), 0);
    }
}
