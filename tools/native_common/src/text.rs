//! Classic call_ext exports (`call_ext("lib", "name")(...)` without "byond:"): BYOND passes C strings and takes one back

use std::cell::RefCell;
use std::ffi::{CStr, CString};
use std::os::raw::{c_char, c_int};
use std::panic::{catch_unwind, AssertUnwindSafe};

thread_local! {
	static ANSWER: RefCell<CString> = RefCell::new(CString::default());
}

/// The arguments as text (bytes that aren't UTF-8 become U+FFFD)
///
/// # Safety
/// `argv` must point at `argc` C strings, as BYOND passes them, or be null.
pub unsafe fn arguments(argc: c_int, argv: *const *const c_char) -> Vec<String> {
	if argv.is_null() || argc <= 0 {
		return Vec::new();
	}
	(0..argc as usize)
		.map(|i| {
			let p = *argv.add(i);
			if p.is_null() {
				String::new()
			} else {
				CStr::from_ptr(p).to_string_lossy().into_owned()
			}
		})
		.collect()
}

/// One argument's bytes, as they came, or None past the end: for exports that mustn't allocate per call (log_write)
///
/// # Safety
/// As [`arguments`]. The bytes live as long as BYOND keeps the call's strings, which is the call.
pub unsafe fn argument_bytes<'a>(argc: c_int, argv: *const *const c_char, index: usize) -> Option<&'a [u8]> {
	if argv.is_null() || index >= argc.max(0) as usize {
		return None;
	}
	let p = *argv.add(index);
	if p.is_null() {
		None
	} else {
		Some(CStr::from_ptr(p).to_bytes())
	}
}

/// Hands BYOND a string: kept until this thread's next answer, which is longer than BYOND needs it. "" costs no allocation.
pub fn answer(text: &str) -> *const c_char {
	if text.is_empty() {
		return c"".as_ptr();
	}
	ANSWER.with(|cell| {
		*cell.borrow_mut() = CString::new(text.replace('\0', "")).unwrap_or_default();
		cell.borrow().as_ptr()
	})
}

/// Runs a string export behind catch_unwind: its answer, or `on_panic` if it panicked
pub fn guarded(on_panic: &str, call: impl FnOnce() -> String) -> *const c_char {
	match catch_unwind(AssertUnwindSafe(call)) {
		Ok(text) => answer(&text),
		Err(_) => answer(on_panic),
	}
}

#[cfg(test)]
mod tests {
	use super::*;

	fn read(p: *const c_char) -> String {
		unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned()
	}

	#[test]
	fn arguments_come_through() {
		let a = CString::new("8080").unwrap();
		let b = CString::new("all").unwrap();
		let argv = [a.as_ptr(), std::ptr::null(), b.as_ptr()];
		assert_eq!(unsafe { arguments(3, argv.as_ptr()) }, vec!["8080".to_string(), String::new(), "all".to_string()]);
		assert!(unsafe { arguments(0, std::ptr::null()) }.is_empty());
		assert_eq!(unsafe { argument_bytes(3, argv.as_ptr(), 2) }, Some(b"all".as_slice()));
		assert_eq!(unsafe { argument_bytes(3, argv.as_ptr(), 1) }, None);
		assert_eq!(unsafe { argument_bytes(3, argv.as_ptr(), 3) }, None);
	}

	#[test]
	fn answers_and_panics() {
		assert_eq!(read(answer("ok")), "ok");
		assert_eq!(read(answer("")), "");
		assert_eq!(read(answer("a\0b")), "ab");
		assert_eq!(read(guarded("error: panicked", || "fine".into())), "fine");
		assert_eq!(read(guarded("error: panicked", || panic!("boom"))), "error: panicked");
	}
}
