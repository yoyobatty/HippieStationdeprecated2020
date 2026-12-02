//! byondcore.dll's own functions (BYOND's byondapi.h), looked up by name the first time they're wanted, so a library works with any
//! 516 build that has them and fails soft (the engine says so, DM uses its own code) on one that doesn't

use crate::value::ByondValue;
use std::ffi::c_void;
use std::sync::OnceLock;

#[cfg(windows)]
mod platform {
	use std::ffi::c_void;
	extern "system" {
		pub fn GetModuleHandleA(name: *const u8) -> *mut c_void;
		pub fn GetProcAddress(module: *mut c_void, name: *const u8) -> *mut c_void;
	}

	pub fn find(name: &[u8]) -> *mut c_void {
		unsafe {
			let module = GetModuleHandleA(b"byondcore.dll\0".as_ptr());
			if module.is_null() {
				return std::ptr::null_mut();
			}
			GetProcAddress(module, name.as_ptr())
		}
	}
}

#[cfg(not(windows))]
mod platform {
	use std::ffi::c_void;
	extern "C" {
		fn dlsym(handle: *mut c_void, name: *const u8) -> *mut c_void;
	}

	pub fn find(name: &[u8]) -> *mut c_void {
		unsafe { dlsym(std::ptr::null_mut(), name.as_ptr()) }
	}
}

/// A byondcore function by its name, which must end in a 0 byte (b"Byond_ReadList\0"); null if this build has none by that name
pub fn find(name: &[u8]) -> *mut c_void {
	debug_assert!(name.last() == Some(&0), "find() wants a 0-terminated name");
	platform::find(name)
}

pub type ReadListFn = unsafe extern "C" fn(loc: *const ByondValue, list: *mut ByondValue, len: *mut u32) -> bool;
pub type WriteListFn = unsafe extern "C" fn(loc: *const ByondValue, list: *const ByondValue, len: u32) -> bool;

/// Reading and writing whole lists: all most engines need
pub struct Lists {
	pub read_list: ReadListFn,
	pub write_list: WriteListFn,
}

/// The list calls, or None when byondcore.dll isn't loaded or hasn't got them
pub fn lists() -> Option<&'static Lists> {
	static LISTS: OnceLock<Option<Lists>> = OnceLock::new();
	LISTS
		.get_or_init(|| {
			let read = find(b"Byond_ReadList\0");
			let write = find(b"Byond_WriteList\0");
			if read.is_null() || write.is_null() {
				return None;
			}
			unsafe {
				Some(Lists {
					read_list: std::mem::transmute::<*mut c_void, ReadListFn>(read),
					write_list: std::mem::transmute::<*mut c_void, WriteListFn>(write),
				})
			}
		})
		.as_ref()
}

/// Reads a DM list into `into`, growing it as BYOND asks. `start` is the length to try first (an engine whose lists run long saves
/// a second call with a bigger one).
pub fn read_values(lists: &Lists, list: &ByondValue, into: &mut Vec<ByondValue>, start: usize) -> Result<(), String> {
	if into.len() < start {
		into.resize(start, ByondValue::null());
	}
	loop {
		let mut len = into.capacity() as u32;
		into.resize(len as usize, ByondValue::null());
		if unsafe { (lists.read_list)(list, into.as_mut_ptr(), &mut len) } {
			into.truncate(len as usize);
			return Ok(());
		}
		if len as usize <= into.len() {
			return Err("couldn't read a list".into());
		}
		into.resize(len as usize, ByondValue::null());
	}
}

/// Replaces a DM list's contents with `values`
pub fn write_values(lists: &Lists, list: &ByondValue, values: &[ByondValue]) -> Result<(), String> {
	if unsafe { (lists.write_list)(list, values.as_ptr(), values.len() as u32) } {
		Ok(())
	} else {
		Err("couldn't write a result list".into())
	}
}

#[cfg(test)]
mod tests {
	use super::*;

	#[test]
	fn no_byond_no_lists() {
		// cargo test runs outside dd.exe: there's no byondcore.dll to find anything in
		assert!(find(b"Byond_ReadList\0").is_null());
		assert!(lists().is_none());
	}
}
