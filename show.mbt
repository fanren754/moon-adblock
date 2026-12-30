// Show derivation is deprecated in rc3. Reuse the standard Debug renderer
// so printed values and assertion failures use the same representation.

///|
pub impl Show for ResourceType with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for Party with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for Decision with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for RequestError with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for Request with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for DiagnosticCode with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for Severity with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for Diagnostic with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for Evidence with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for Change with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for Page with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for PagePolicy with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for ListStats with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for CosmeticMatch with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for CosmeticResult with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for CosmeticException with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for CosmeticExplanation with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for CosmeticChange with fn to_string(self) {
  @debug.to_string(self)
}

///|
pub impl Show for SuffixTable with fn to_string(self) {
  @debug.to_string(self)
}
