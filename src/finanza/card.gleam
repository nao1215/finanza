//// Payment card numbers (PANs): Luhn check, brand detection, masking
//// and expiry dates.
////
//// Brands are detected from a fixed snapshot of prefix and length rules
//// taken in May 2026. This is not a BIN database and does not identify
//// issuers.
////
//// Every function that reads a card number or an expiry rejects input
//// over 1,000 bytes before reading it, as `decimal.parse` does: a card
//// number has at most 19 digits, so the limit leaves room for any
//// spacing, and a long input costs no more than a short one. `validate`,
//// `mask`, `last_four` and `bin` return `InvalidLength` with the byte
//// count, `detect_brand` returns `Unknown`, `luhn_valid` returns `False`
//// and `parse_expiry` returns `Error(Nil)`. `normalize` returns its whole
//// input transformed, whatever its length.

import gleam/bool
import gleam/int
import gleam/list
import gleam/result
import gleam/string

/// A card brand. `Unknown` means no prefix and length rule matched.
///
pub type Brand {
  Visa
  Mastercard
  AmericanExpress
  Discover
  Jcb
  DinersClub
  UnionPay
  Unknown
}

/// Why a card number was rejected.
///
pub type ValidationError {
  /// Nothing was left after removing spaces and separators.
  EmptyInput
  /// A character other than a digit was left after `normalize`.
  InvalidCharacter
  /// The number has too few or too many digits, or the input is over
  /// 1,000 bytes, and then `length` is its byte count, not a count of
  /// digits: such input is not read.
  InvalidLength(length: Int)
  /// The number fails the Luhn check.
  InvalidLuhn
  /// The number passes the Luhn check but matches no brand.
  UnknownBrand
}

/// Options for `mask`. Start from `default_mask` and change the fields
/// you need.
///
pub type MaskOptions {
  MaskOptions(
    /// Digits to show at the start.
    keep_first: Int,
    /// Digits to show at the end.
    keep_last: Int,
    /// Shown in place of each hidden digit.
    mask_character: String,
    /// Digits per group. 0 or less turns grouping off.
    group_size: Int,
    /// Put between groups.
    group_separator: String,
  )
}

/// Shows the first 4 and last 4 digits, hides the rest with `*`, and
/// groups by 4 with spaces: `"4111 **** **** 1111"`.
///
pub const default_mask =
  MaskOptions(
    keep_first: 4,
    keep_last: 4,
    mask_character: "*",
    group_size: 4,
    group_separator: " ",
  )

// The most bytes a card number or expiry may have, the limit of
// `decimal.parse`.
const max_input_bytes: Int = 1000

// The input's byte count when it is over the limit.
fn too_long(input: String) -> Result(Nil, ValidationError) {
  let size = string.byte_size(input)
  use <- bool.guard(
    when: size > max_input_bytes,
    return: Error(InvalidLength(length: size)),
  )
  Ok(Nil)
}

/// A card expiry month and four-digit year.
///
pub type Expiry {
  Expiry(month: Int, year: Int)
}

// --- Normalization ------------------------------------------------------

/// Removes ASCII whitespace and the separators `-`, `_` and `.`, and
/// turns fullwidth and Arabic-Indic digits into ASCII digits. Other
/// characters are kept, so the result may still not be all digits.
///
/// ## Examples
///
/// ```gleam
/// card.normalize("4111-1111 1111.1111")
/// // -> "4111111111111111"
/// ```
///
pub fn normalize(pan: String) -> String {
  pan
  |> string.to_graphemes
  |> list.filter(keeping: is_pan_char)
  |> list.map(with: fold_digit_grapheme)
  |> string.concat
}

fn is_pan_char(grapheme: String) -> Bool {
  case grapheme {
    " " | "\t" | "\n" | "\r" | "\r\n" | "\u{000B}" | "\u{000C}" -> False
    "-" | "_" | "." -> False
    _ -> True
  }
}

fn fold_digit_grapheme(grapheme: String) -> String {
  case grapheme {
    "\u{FF10}" | "\u{0660}" | "\u{06F0}" -> "0"
    "\u{FF11}" | "\u{0661}" | "\u{06F1}" -> "1"
    "\u{FF12}" | "\u{0662}" | "\u{06F2}" -> "2"
    "\u{FF13}" | "\u{0663}" | "\u{06F3}" -> "3"
    "\u{FF14}" | "\u{0664}" | "\u{06F4}" -> "4"
    "\u{FF15}" | "\u{0665}" | "\u{06F5}" -> "5"
    "\u{FF16}" | "\u{0666}" | "\u{06F6}" -> "6"
    "\u{FF17}" | "\u{0667}" | "\u{06F7}" -> "7"
    "\u{FF18}" | "\u{0668}" | "\u{06F8}" -> "8"
    "\u{FF19}" | "\u{0669}" | "\u{06F9}" -> "9"
    _ -> grapheme
  }
}

// --- Luhn ---------------------------------------------------------------

/// Returns `True` when `digits` passes the Luhn check. Returns `False`
/// for an empty string, any character other than an ASCII digit, or
/// input over 1,000 bytes, so call `normalize` first on typed input.
///
/// ## Examples
///
/// ```gleam
/// card.luhn_valid("79927398713")
/// // -> True
/// ```
///
/// ```gleam
/// card.luhn_valid("7992 7398 713")
/// // -> False
/// ```
///
pub fn luhn_valid(digits: String) -> Bool {
  use <- bool.guard(when: too_long(digits) != Ok(Nil), return: False)
  case digits |> string.to_graphemes |> list.try_map(digit_value) {
    Ok([_, ..] as values) -> luhn_sum(values) % 10 == 0
    Ok([]) | Error(Nil) -> False
  }
}

fn luhn_sum(digits: List(Int)) -> Int {
  digits
  |> list.reverse
  |> list.index_fold(0, fn(sum, digit, index) {
    sum + luhn_contribution(digit, index)
  })
}

fn luhn_contribution(value: Int, index: Int) -> Int {
  use <- bool.guard(when: index % 2 == 0, return: value)
  let doubled = value * 2
  use <- bool.guard(when: doubled > 9, return: doubled - 9)
  doubled
}

fn digit_value(character: String) -> Result(Int, Nil) {
  case character {
    "0" -> Ok(0)
    "1" -> Ok(1)
    "2" -> Ok(2)
    "3" -> Ok(3)
    "4" -> Ok(4)
    "5" -> Ok(5)
    "6" -> Ok(6)
    "7" -> Ok(7)
    "8" -> Ok(8)
    "9" -> Ok(9)
    _ -> Error(Nil)
  }
}

// --- Brand detection ----------------------------------------------------

/// Returns the brand that the prefix and length of the normalized
/// number match, without the Luhn check. Use `validate` to check both.
///
pub fn detect_brand(pan: String) -> Brand {
  case read_digits(pan) {
    Ok(digits) -> classify_brand(digits)
    Error(InvalidCharacter)
    | Error(EmptyInput)
    | Error(InvalidLength(_))
    | Error(InvalidLuhn)
    | Error(UnknownBrand) -> Unknown
  }
}

fn classify_brand(pan: String) -> Brand {
  let length = string.length(pan)
  // UnionPay is checked before Discover, so the co-branded range
  // 622126-622925 is reported as UnionPay.
  use <- bool.guard(when: amex_matches(pan, length), return: AmericanExpress)
  use <- bool.guard(when: diners_matches(pan, length), return: DinersClub)
  use <- bool.guard(when: jcb_matches(pan, length), return: Jcb)
  use <- bool.guard(when: mastercard_matches(pan, length), return: Mastercard)
  use <- bool.guard(when: visa_matches(pan, length), return: Visa)
  use <- bool.guard(when: unionpay_matches(pan, length), return: UnionPay)
  use <- bool.guard(when: discover_matches(pan, length), return: Discover)
  Unknown
}

fn visa_matches(pan: String, length: Int) -> Bool {
  string.starts_with(pan, "4")
  && { length == 13 || length == 16 || length == 19 }
}

fn mastercard_matches(pan: String, length: Int) -> Bool {
  use <- bool.guard(when: length != 16, return: False)
  prefix_in_range(pan:, digits: 2, low: 51, high: 55)
  || prefix_in_range(pan:, digits: 4, low: 2221, high: 2720)
}

fn amex_matches(pan: String, length: Int) -> Bool {
  length == 15
  && { string.starts_with(pan, "34") || string.starts_with(pan, "37") }
}

fn discover_matches(pan: String, length: Int) -> Bool {
  use <- bool.guard(when: length < 16 || length > 19, return: False)
  string.starts_with(pan, "6011")
  || string.starts_with(pan, "65")
  || prefix_in_range(pan:, digits: 3, low: 644, high: 649)
}

fn jcb_matches(pan: String, length: Int) -> Bool {
  use <- bool.guard(when: length < 16 || length > 19, return: False)
  prefix_in_range(pan:, digits: 4, low: 3528, high: 3589)
}

fn diners_matches(pan: String, length: Int) -> Bool {
  // Diners numbers are 14 to 19 digits; payment providers publish
  // 16-digit test numbers such as 3056930009020004.
  use <- bool.guard(when: length < 14 || length > 19, return: False)
  prefix_in_range(pan:, digits: 3, low: 300, high: 305)
  || string.starts_with(pan, "36")
  || string.starts_with(pan, "38")
  || string.starts_with(pan, "39")
}

fn unionpay_matches(pan: String, length: Int) -> Bool {
  string.starts_with(pan, "62") && length >= 16 && length <= 19
}

fn prefix_in_range(
  pan pan: String,
  digits digits: Int,
  low low: Int,
  high high: Int,
) -> Bool {
  case int.parse(string.slice(pan, 0, digits)) {
    Ok(value) -> value >= low && value <= high
    Error(Nil) -> False
  }
}

/// Returns a short upper-case name for the brand, such as `"VISA"` or
/// `"AMEX"`.
///
pub fn brand_to_string(brand: Brand) -> String {
  case brand {
    Visa -> "VISA"
    Mastercard -> "MASTERCARD"
    AmericanExpress -> "AMEX"
    Discover -> "DISCOVER"
    Jcb -> "JCB"
    DinersClub -> "DINERS"
    UnionPay -> "UNIONPAY"
    Unknown -> "UNKNOWN"
  }
}

// --- Full validation ----------------------------------------------------

/// Normalizes the number, then checks that it has 12 to 19 digits,
/// passes the Luhn check and matches a brand.
///
/// ## Examples
///
/// ```gleam
/// card.validate("4111 1111 1111 1111")
/// // -> Ok(card.Visa)
/// ```
///
/// ```gleam
/// card.validate("4111 1111 1111 1112")
/// // -> Error(card.InvalidLuhn)
/// ```
///
pub fn validate(pan: String) -> Result(Brand, ValidationError) {
  use digits <- result.try(read_digits(pan))
  let length = string.length(digits)
  use <- bool.guard(
    when: length < 12 || length > 19,
    return: Error(InvalidLength(length: length)),
  )
  use <- bool.guard(when: !luhn_valid(digits), return: Error(InvalidLuhn))
  case classify_brand(digits) {
    Unknown -> Error(UnknownBrand)
    brand -> Ok(brand)
  }
}

// The normalized number, once it is known to be one or more digits.
fn read_digits(pan: String) -> Result(String, ValidationError) {
  use _ <- result.try(too_long(pan))
  let normalized = normalize(pan)
  use <- bool.guard(when: normalized == "", return: Error(EmptyInput))
  normalized
  |> string.to_graphemes
  |> list.try_each(digit_value)
  |> result.replace(normalized)
  |> result.replace_error(InvalidCharacter)
}

// --- Masking and extraction --------------------------------------------

/// Normalizes the number and hides the middle digits. The shown start,
/// the hidden middle and the shown end are grouped separately, so a
/// 15-digit Amex keeps its last 4 digits together.
///
/// ## Examples
///
/// ```gleam
/// card.mask("378282246310005", with: card.default_mask)
/// // -> Ok("3782 **** *** 0005")
/// ```
///
pub fn mask(
  pan: String,
  with options: MaskOptions,
) -> Result(String, ValidationError) {
  use digits <- result.try(read_digits(pan))
  let length = string.length(digits)
  let keep_first = int.clamp(options.keep_first, min: 0, max: length)
  let keep_last = int.clamp(options.keep_last, min: 0, max: length - keep_first)
  let mask_count = length - keep_first - keep_last
  let first_block = string.slice(digits, 0, keep_first)
  let mask_block = string.repeat(options.mask_character, mask_count)
  let last_block = string.slice(digits, length - keep_last, keep_last)
  let blocks = [first_block, mask_block, last_block]
  use <- bool.guard(
    when: options.group_size <= 0,
    return: Ok(string.concat(blocks)),
  )
  blocks
  |> list.flat_map(with: chunks(_, options.group_size))
  |> string.join(with: options.group_separator)
  |> Ok
}

fn chunks(value: String, size: Int) -> List(String) {
  value
  |> string.to_graphemes
  |> list.sized_chunk(into: size)
  |> list.map(string.concat)
}

/// Returns the last 4 digits of the normalized number.
///
pub fn last_four(pan: String) -> Result(String, ValidationError) {
  use digits <- result.try(read_digits(pan))
  let length = string.length(digits)
  use <- bool.guard(
    when: length < 4,
    return: Error(InvalidLength(length: length)),
  )
  Ok(string.slice(digits, length - 4, 4))
}

/// Returns the first 6 digits of the normalized number, its bank
/// identification number.
///
pub fn bin(pan: String) -> Result(String, ValidationError) {
  use digits <- result.try(read_digits(pan))
  let length = string.length(digits)
  use <- bool.guard(
    when: length < 6,
    return: Error(InvalidLength(length: length)),
  )
  Ok(string.slice(digits, 0, 6))
}

// --- Expiry -------------------------------------------------------------

/// Returns `True` when a card with this expiry can still be used in the
/// month `today`, that is when `expiry` is not earlier than `today`.
/// Returns `False` when either month is outside 1 to 12.
///
/// ## Examples
///
/// ```gleam
/// card.expiry_valid(card.Expiry(month: 5, year: 2026), today: card.Expiry(month: 5, year: 2026))
/// // -> True
/// ```
///
pub fn expiry_valid(expiry: Expiry, today today: Expiry) -> Bool {
  use <- bool.guard(when: expiry.month < 1 || expiry.month > 12, return: False)
  use <- bool.guard(when: today.month < 1 || today.month > 12, return: False)
  use <- bool.guard(when: expiry.year > today.year, return: True)
  use <- bool.guard(when: expiry.year < today.year, return: False)
  expiry.month >= today.month
}

/// Parses an expiry written as `MM/YY`, `MM/YYYY`, `MMYY` or `MMYYYY`,
/// with `/`, `-` or `.` between the parts. Surrounding whitespace is
/// ignored, and a two-digit year `YY` means `20YY`. A one-digit month
/// needs a separator, since `"126"` could be January 2026 or December
/// 2006.
///
/// ## Examples
///
/// ```gleam
/// card.parse_expiry("12/28")
/// // -> Ok(card.Expiry(month: 12, year: 2028))
/// ```
///
/// ```gleam
/// card.parse_expiry("13/28")
/// // -> Error(Nil)
/// ```
///
pub fn parse_expiry(input: String) -> Result(Expiry, Nil) {
  use _ <- result.try(too_long(input) |> result.replace_error(Nil))
  use #(month, year) <- result.try(extract_month_year(string.trim(input)))
  use month <- result.try(parse_month(month))
  use year <- result.map(parse_year(year))
  Expiry(month:, year:)
}

fn extract_month_year(trimmed: String) -> Result(#(String, String), Nil) {
  case list.find_map(["/", "-", "."], string.split_once(trimmed, on: _)) {
    Ok(parts) -> Ok(parts)
    Error(Nil) ->
      case string.length(trimmed) {
        4 | 6 -> Ok(#(string.slice(trimmed, 0, 2), string.slice(trimmed, 2, 4)))
        _ -> Error(Nil)
      }
  }
}

fn parse_month(text: String) -> Result(Int, Nil) {
  case int.parse(string.trim(text)) {
    Ok(month) if month >= 1 && month <= 12 -> Ok(month)
    _ -> Error(Nil)
  }
}

fn parse_year(text: String) -> Result(Int, Nil) {
  let trimmed = string.trim(text)
  case string.length(trimmed), int.parse(trimmed) {
    _, Ok(year) if year < 0 -> Error(Nil)
    4, Ok(year) -> Ok(year)
    2, Ok(year) -> Ok(2000 + year)
    _, _ -> Error(Nil)
  }
}
