#![allow(non_snake_case)]
use super::{STATE, virtual_files::global_bytes};
use crate::core::{ClipboardKind, engine::Preparation};
use std::{
    cell::OnceCell,
    rc::Rc,
    time::{Duration, Instant},
};
use windows::{
    Win32::{
        Foundation::*,
        System::{Com::*, DataExchange::RegisterClipboardFormatW},
        UI::{Shell::SHCreateStdEnumFmtEtc, WindowsAndMessaging::*},
    },
    core::{BOOL, HRESULT, Ref, Result, implement, w},
};

const WAIT: Duration = Duration::from_secs(5);

pub(super) enum Presentation {
    Formats(Vec<(u32, Vec<u8>)>),
    Files(IDataObject),
}

pub(super) struct Deferred {
    pub preparation: Preparation,
    pub ready: OnceCell<Presentation>,
    deadline: OnceCell<Instant>,
}
impl Deferred {
    pub fn new(preparation: Preparation) -> Self {
        Self {
            preparation,
            ready: OnceCell::new(),
            deadline: OnceCell::new(),
        }
    }
    fn wait(&self) -> Result<&Presentation> {
        let deadline = *self.deadline.get_or_init(|| Instant::now() + WAIT);
        loop {
            if let Some(data) = self.ready.get() {
                return Ok(data);
            }
            if Instant::now() >= deadline {
                return Err(HRESULT::from_win32(ERROR_TIMEOUT.0).into());
            }
            let node = STATE
                .with_borrow(|s| {
                    s.deferred
                        .as_ref()
                        .filter(|d| std::ptr::eq(d.as_ref(), self))
                        .and(s.node.clone())
                })
                .ok_or(E_FAIL)?;
            {
                let engine = node.engine.lock().unwrap();
                if engine
                    .current
                    .as_ref()
                    .is_some_and(|o| self.preparation.matches(o))
                {
                    drop(engine);
                    super::receive(&node, None).map_err(|_| E_FAIL)?;
                    if self.ready.get().is_some() {
                        continue;
                    }
                } else if !engine.preparing.as_ref().is_some_and(|p| {
                    p.device == self.preparation.device && p.sequence == self.preparation.sequence
                }) {
                    return Err(E_FAIL.into());
                }
            }
            // Dispatch synchronous ownership changes without running queued timer callbacks.
            unsafe {
                let _ = PeekMessageW(&mut MSG::default(), None, 0, 0, PM_NOREMOVE);
            }
            std::thread::sleep(Duration::from_millis(10));
        }
    }
}

#[implement(IDataObject)]
struct Placeholder {
    pending: Rc<Deferred>,
    formats: Vec<FORMATETC>,
}
pub(super) fn object(pending: Rc<Deferred>) -> IDataObject {
    let format = |cfFormat: u16, medium: TYMED| FORMATETC {
        cfFormat,
        dwAspect: DVASPECT_CONTENT.0,
        lindex: -1,
        tymed: medium.0 as u32,
        ..Default::default()
    };
    let formats = match pending.preparation.kind {
        ClipboardKind::Text => vec![format(13, TYMED_HGLOBAL)],
        ClipboardKind::Image => vec![format(17, TYMED_HGLOBAL)],
        ClipboardKind::Files => unsafe {
            vec![
                format(
                    RegisterClipboardFormatW(w!("FileGroupDescriptorW")) as u16,
                    TYMED_HGLOBAL,
                ),
                format(
                    RegisterClipboardFormatW(w!("FileContents")) as u16,
                    TYMED_ISTREAM,
                ),
                format(
                    RegisterClipboardFormatW(w!("Preferred DropEffect")) as u16,
                    TYMED_HGLOBAL,
                ),
                format(
                    RegisterClipboardFormatW(w!("Rustboard.Origin.v1")) as u16,
                    TYMED_HGLOBAL,
                ),
            ]
        },
    };
    Placeholder { pending, formats }.into()
}
impl IDataObject_Impl for Placeholder_Impl {
    fn GetData(&self, input: *const FORMATETC) -> Result<STGMEDIUM> {
        self.QueryGetData(input).ok()?;
        let id = unsafe { (*input).cfFormat } as u32;
        // Explorer probes the drop effect while holding the clipboard open.
        // Handoff files are always copies, even before the descriptors arrive.
        if self.pending.preparation.kind == ClipboardKind::Files
            && self.pending.ready.get().is_none()
        {
            if id == unsafe { RegisterClipboardFormatW(w!("Preferred DropEffect")) } {
                return medium(&1u32.to_le_bytes());
            }
            if id == unsafe { RegisterClipboardFormatW(w!("Rustboard.Origin.v1")) } {
                return medium(super::virtual_files::ORIGIN);
            }
        }
        match self.pending.wait()? {
            Presentation::Files(object) => unsafe { object.GetData(input) },
            Presentation::Formats(formats) => {
                let (_, bytes) = formats.iter().find(|f| f.0 == id).ok_or(DV_E_FORMATETC)?;
                medium(bytes)
            }
        }
    }
    fn QueryGetData(&self, input: *const FORMATETC) -> HRESULT {
        let Some(f) = (unsafe { input.as_ref() }) else {
            return E_POINTER;
        };
        if let Some(Presentation::Files(object)) = self.pending.ready.get() {
            return unsafe { object.QueryGetData(input) };
        }
        if self.formats.iter().any(|a| {
            a.cfFormat == f.cfFormat
                && a.dwAspect == f.dwAspect
                && a.tymed & f.tymed != 0
                && f.ptd.is_null()
                && (f.lindex == -1 || a.tymed == TYMED_ISTREAM.0 as u32)
        }) {
            S_OK
        } else {
            DV_E_FORMATETC
        }
    }
    fn SetData(&self, f: *const FORMATETC, m: *const STGMEDIUM, release: BOOL) -> Result<()> {
        match self.pending.ready.get() {
            Some(Presentation::Files(object)) => unsafe { object.SetData(f, m, release.as_bool()) },
            _ => Err(DV_E_FORMATETC.into()),
        }
    }
    fn GetDataHere(&self, _: *const FORMATETC, _: *mut STGMEDIUM) -> Result<()> {
        Err(DV_E_FORMATETC.into())
    }
    fn GetCanonicalFormatEtc(&self, _: *const FORMATETC, out: *mut FORMATETC) -> HRESULT {
        if !out.is_null() {
            unsafe {
                (*out).ptd = std::ptr::null_mut();
            }
        }
        E_NOTIMPL
    }
    fn EnumFormatEtc(&self, direction: u32) -> Result<IEnumFORMATETC> {
        if direction != DATADIR_GET.0 as u32 {
            return Err(E_NOTIMPL.into());
        }
        unsafe { SHCreateStdEnumFmtEtc(&self.formats) }
    }
    fn DAdvise(&self, _: *const FORMATETC, _: u32, _: Ref<'_, IAdviseSink>) -> Result<u32> {
        Err(OLE_E_ADVISENOTSUPPORTED.into())
    }
    fn DUnadvise(&self, _: u32) -> Result<()> {
        Err(OLE_E_ADVISENOTSUPPORTED.into())
    }
    fn EnumDAdvise(&self) -> Result<IEnumSTATDATA> {
        Err(OLE_E_ADVISENOTSUPPORTED.into())
    }
}

fn medium(bytes: &[u8]) -> Result<STGMEDIUM> {
    Ok(STGMEDIUM {
        tymed: TYMED_HGLOBAL.0 as u32,
        u: STGMEDIUM_0 {
            hGlobal: global_bytes(bytes)?,
        },
        ..Default::default()
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::{
        Content, FileEntry,
        engine::new_id,
        transport::{Identity, Node, Peer},
    };
    use std::{net::TcpListener, sync::Arc};
    use windows::Win32::System::{
        Memory::{GlobalLock, GlobalUnlock},
        Ole::ReleaseStgMedium,
    };

    #[test]
    fn early_paste_waits_once_then_reads_the_matching_offer() {
        unsafe {
            CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok().unwrap();
        }
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let address = listener.local_addr().unwrap();
        let source = Node::new(Identity::generate().unwrap(), vec![]);
        let peer = Peer {
            address,
            fingerprint: source.identity.pin(),
        };
        let node = Node::new(Identity::generate().unwrap(), vec![peer.clone()]);
        source.peers.lock().unwrap().push(Peer {
            address,
            fingerprint: node.identity.pin(),
        });
        let server = source.serve(listener, |_| false).unwrap();
        for count in [0, 1, 3, 4] {
            let kind = match count {
                0 => ClipboardKind::Text,
                4 => ClipboardKind::Image,
                _ => ClipboardKind::Files,
            };
            let mut engine = source.engine.lock().unwrap();
            let offer = match kind {
                ClipboardKind::Text => engine
                    .local(Content::text("early"), Default::default())
                    .unwrap(),
                ClipboardKind::Image => {
                    use base64::Engine;
                    let bytes=base64::prelude::BASE64_STANDARD.decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=").unwrap();
                    let path = std::env::temp_dir().join(format!("{}.png", new_id()));
                    std::fs::write(&path, bytes).unwrap();
                    crate::app::image_file::offer(&mut engine, path).unwrap()
                }
                ClipboardKind::Files => {
                    let files: Vec<_> = (0..count)
                        .map(|i| FileEntry {
                            file_id: new_id(),
                            relative_path: format!("{i}.txt"),
                            directory: false,
                            size: Some(16),
                            version: "test".into(),
                            media_type: "text/plain".into(),
                            modified_ms: None,
                            executable: None,
                        })
                        .collect();
                    let sources = files
                        .iter()
                        .map(|f| {
                            (
                                f.file_id.clone(),
                                Arc::new(crate::test_pattern::PatternSource::new(16))
                                    as Arc<dyn crate::core::ReadAt>,
                            )
                        })
                        .collect();
                    engine.local(Content::Files { files }, sources).unwrap()
                }
            };
            drop(engine);
            let mut receiver = node.engine.lock().unwrap();
            assert!(
                receiver
                    .prepare(peer.device(), offer.event_sequence, kind)
                    .unwrap()
            );
            let d = Rc::new(Deferred::new(receiver.preparing.clone().unwrap()));
            drop(receiver);
            STATE.with_borrow_mut(|s| {
                s.node = Some(node.clone());
                s.deferred = Some(d.clone());
            });
            let object = object(d.clone());
            let f = FORMATETC {
                cfFormat: match kind {
                    ClipboardKind::Text => 13,
                    ClipboardKind::Image => 17,
                    ClipboardKind::Files => unsafe {
                        RegisterClipboardFormatW(w!("FileGroupDescriptorW")) as u16
                    },
                },
                dwAspect: 1,
                lindex: -1,
                tymed: 1,
                ..Default::default()
            };
            assert_eq!(unsafe { object.QueryGetData(&f) }, S_OK);
            if kind == ClipboardKind::Files {
                for (name, expected) in [
                    (w!("Preferred DropEffect"), &1u32.to_le_bytes()[..]),
                    (
                        w!("Rustboard.Origin.v1"),
                        super::super::virtual_files::ORIGIN,
                    ),
                ] {
                    unsafe {
                        let request = FORMATETC {
                            cfFormat: RegisterClipboardFormatW(name) as u16,
                            ..f
                        };
                        let mut result = object.GetData(&request).unwrap();
                        let h = result.u.hGlobal;
                        let p = GlobalLock(h).cast::<u8>();
                        assert!(!p.is_null());
                        assert_eq!(std::slice::from_raw_parts(p, expected.len()), expected);
                        let _ = GlobalUnlock(h);
                        ReleaseStgMedium(&mut result);
                    }
                }
            }
            assert!(d.deadline.get().is_none());
            let b = node.clone();
            let p = peer.clone();
            let sender = std::thread::spawn(move || {
                std::thread::sleep(Duration::from_millis(40));
                b.accept(offer, p).unwrap();
            });
            unsafe {
                let mut medium = object.GetData(&f).unwrap();
                let h = medium.u.hGlobal;
                let data = GlobalLock(h).cast::<u32>();
                assert!(!data.is_null());
                match kind {
                    ClipboardKind::Text => assert_eq!(
                        std::slice::from_raw_parts(data.cast::<u16>(), 6),
                        [101, 97, 114, 108, 121, 0]
                    ),
                    ClipboardKind::Image => assert_eq!(*data, 124),
                    ClipboardKind::Files => assert_eq!(*data, count),
                }
                let _ = GlobalUnlock(h);
                ReleaseStgMedium(&mut medium);
            }
            sender.join().unwrap();
        }
        STATE.with_borrow_mut(|s| *s = Default::default());
        node.shutdown();
        source.shutdown();
        server.join().unwrap();
        unsafe {
            CoUninitialize();
        }
    }

    #[test]
    fn repeated_requests_share_one_timeout_but_ready_data_is_readable() {
        let d = Deferred::new(Preparation {
            device: new_id(),
            sequence: 1,
            kind: ClipboardKind::Text,
            started: Instant::now(),
        });
        d.deadline.set(Instant::now()).unwrap();
        for _ in 0..2 {
            assert_eq!(
                d.wait().err().unwrap().code(),
                HRESULT::from_win32(ERROR_TIMEOUT.0)
            );
        }
        assert!(d.ready.set(Presentation::Formats(vec![])).is_ok());
        assert!(d.wait().is_ok());
    }
}
