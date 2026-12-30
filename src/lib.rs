#![deny(unsafe_op_in_unsafe_fn)]
mod engine;
mod config;
mod protected;
use std::{cell::RefCell,rc::Rc,collections::BTreeMap,ffi::{CStr,c_char}};
thread_local! {
    static LIVE: RefCell<Option<Rc<engine::Engine>>> = const { RefCell::new(None) };
}
/// Safety: Swift calls on main with a live NUL-terminated JSON buffer.
/// Replacing the engine also invalidates pending checks for removed rules.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qp_apply(json: *const c_char) -> bool {
    if objc2::MainThreadMarker::new().is_none() || json.is_null() { return false; }
    LIVE.with(|slot| {
        slot.borrow_mut().take();
        let bytes = unsafe { CStr::from_ptr(json) }.to_bytes();
        let Ok(map) = serde_json::from_slice::<BTreeMap<String,u32>>(bytes) else {return false};
        if map.is_empty() {return true;}
        let cfg = config::Config {
            enabled:true, apps:map.keys().cloned().collect(),
            delays:map.into_iter().map(|(k,v)|(k.to_ascii_lowercase(),v)).collect(),
            ..Default::default()
        };
        let store = Rc::new(config::Store { data:RefCell::new(cfg) });
        match engine::Engine::start(store, engine::recent::RecentQuits::new_handle()) {
            Ok(engine) => {slot.replace(Some(engine)); true},
            Err(_) => false
        }
    })
}
