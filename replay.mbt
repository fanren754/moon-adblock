///|
/// Replay in caller order. Moving a rule without changing the decision
/// does not produce a change.
pub fn compare(
  old : Engine,
  new : Engine,
  requests : Array[Request],
) -> Array[Change] {
  let changes : Array[Change] = []
  for req in requests {
    let before = explain(old, req)
    let after = explain(new, req)
    if before.decision != after.decision {
      changes.push({ id: req.id, before, after, })
    }
  }
  changes
}
