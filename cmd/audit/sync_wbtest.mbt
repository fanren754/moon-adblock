///|
/// Keep file embedding in the example package, out of the library build.
/// The root black-box test compiles the same block on every backend.
test "README Quick Start equals the executable test" {
  let text = guide.replace_all(old="\r\n", new="\n")
  guard text.split_once("## 快速上手\n") is Some((_, section)) &&
    section.split_once("```moonbit\n") is Some((_, block)) &&
    block.split_once("\n```") is Some((snippet, _)) else {
    fail("missing Quick Start code fence in README.md")
  }
  assert_eq(
    snippet.to_owned(),
    example.replace_all(old="\r\n", new="\n").trim_end().to_owned(),
  )
}
