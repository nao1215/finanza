//// Fixed inputs for the exact arithmetic behind `money` and `interest`,
//// on both targets. The property tests reach these cases only when a
//// random input happens to, so each one is pinned here.

import finanza/decimal
import finanza/internal/limb
import finanza/internal/rounded
import support

pub fn a_quotient_limb_estimated_one_too_low_is_corrected_test() -> Nil {
  let divisor = [0, 9_999_998]
  assert limb.divide(limb.multiply(divisor, [345_533]), divisor)
    == #([345_533], [])
  assert limb.divide(
      limb.multiply(limb.multiply(divisor, [345_533]), divisor),
      divisor,
    )
    == #(limb.multiply(divisor, [345_533]), [])
}

pub fn a_quotient_moves_away_from_zero_only_when_digits_are_dropped_test() -> Nil {
  let one = rounded.from_int(1)
  let three = rounded.from_int(3)
  assert rounded.quotient(one, three, limbs: 1, up: False)
    == rounded.Number(sign: 1, limbs: [3_333_333, 3], exponent: -8)
  assert rounded.quotient(one, three, limbs: 1, up: True)
    == rounded.Number(sign: 1, limbs: [3_333_334, 3], exponent: -8)
  let two = rounded.from_int(2)
  assert rounded.quotient(one, two, limbs: 1, up: True)
    == rounded.quotient(one, two, limbs: 1, up: False)
}

pub fn an_exact_quotient_rounds_half_to_even_test() -> Nil {
  let divide = fn(a, b) {
    rounded.divide_round(
      rounded.from_int(a),
      rounded.from_int(b),
      digits: 0,
      rounding: decimal.HalfEven,
    )
  }
  assert divide(3, 2) == Ok(support.int(2))
  assert divide(5, 2) == Ok(support.int(2))
  // Large operands with a small quotient are in range.
  assert divide(3_000_000_000, 2_000_000_000) == Ok(support.int(2))
}

pub fn rounding_to_the_fewest_places_is_in_range_test() -> Nil {
  let zero = Ok(support.new(coefficient: 0, exponent: 15))
  let thousand = rounded.from_int(1000)
  assert rounded.round(thousand, digits: -15, rounding: decimal.Down) == zero
  assert rounded.divide_round(
      thousand,
      rounded.from_int(1),
      digits: -15,
      rounding: decimal.Down,
    )
    == zero
}
