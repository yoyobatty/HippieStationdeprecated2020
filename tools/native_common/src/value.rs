//! BYOND's CByondValue, as call_ext's "byond:" exports and byondcore's list calls pass it

pub const TYPE_NULL: u8 = 0x00;
pub const TYPE_TURF: u8 = 0x01;
pub const TYPE_NUMBER: u8 = 0x2A;

/// BYOND's CByondValue: a type byte, padding, then a number or a reference. The fields are public: the engines read `kind` and
/// `data` straight off what DM sent.
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ByondValue {
	pub kind: u8,
	pub junk: [u8; 3],
	pub data: u32,
}

impl ByondValue {
	pub fn num(value: f32) -> Self {
		ByondValue { kind: TYPE_NUMBER, junk: [0; 3], data: value.to_bits() }
	}

	pub fn turf(id: u32) -> Self {
		ByondValue { kind: TYPE_TURF, junk: [0; 3], data: id }
	}

	pub fn null() -> Self {
		ByondValue { kind: TYPE_NULL, junk: [0; 3], data: 0 }
	}

	/// The number, or 0 for anything else (nulls from DM growing a list count as 0)
	pub fn as_f32(&self) -> f32 {
		if self.kind == TYPE_NUMBER {
			f32::from_bits(self.data)
		} else {
			0.0
		}
	}

	pub fn as_int(&self) -> i32 {
		self.as_f32() as i32
	}

	pub fn as_number(&self) -> f64 {
		self.as_f32() as f64
	}
}

/// The arguments of a "byond:" export
///
/// # Safety
/// `argv` must point at `argc` values, as BYOND passes them, or be null.
pub unsafe fn arguments<'a>(argc: u32, argv: *const ByondValue) -> &'a [ByondValue] {
	if argv.is_null() || argc == 0 {
		&[]
	} else {
		std::slice::from_raw_parts(argv, argc as usize)
	}
}

#[cfg(test)]
mod tests {
	use super::*;

	#[test]
	fn layout_is_byonds() {
		assert_eq!(std::mem::size_of::<ByondValue>(), 8);
		assert_eq!(std::mem::align_of::<ByondValue>(), 4);
	}

	#[test]
	fn numbers() {
		assert_eq!(ByondValue::num(2.5).as_f32(), 2.5);
		assert_eq!(ByondValue::num(-3.7).as_int(), -3);
		assert_eq!(ByondValue::turf(7).as_f32(), 0.0);
		assert_eq!(ByondValue::null().as_number(), 0.0);
	}

	#[test]
	fn no_arguments() {
		assert!(unsafe { arguments(0, std::ptr::null()) }.is_empty());
		let values = [ByondValue::num(1.0), ByondValue::turf(2)];
		assert_eq!(unsafe { arguments(2, values.as_ptr()) }, &values);
	}
}
