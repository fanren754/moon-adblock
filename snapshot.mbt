///|
/// MADB v1 loading failures. The checksum detects accidental damage only.
#derive(Eq, @debug.Debug)
pub(all) enum SnapshotError {
  Truncated
  InvalidMagic
  UnsupportedVersion
  ChecksumMismatch
  CorruptPayload
  InvalidRegex
}

///|
pub impl Show for SnapshotError with fn to_string(self) {
  @debug.to_string(self)
}

///|
fn snapshot_checksum(payload : BytesView) -> UInt32 {
  let mut hash = 2166136261U
  for i in 0..<payload.length() {
    hash = (hash ^ payload[i].to_uint()) * 16777619U
  }
  hash
}

///|
/// Index zero is the implicit empty string. Assign the other indices in
/// first-use order while writing the records, never by iterating the map.
priv struct SnapshotWriter {
  ids : Map[String, Int32]
  strings : @buffer.Buffer
  records : @buffer.Buffer
}

///|
fn SnapshotWriter::reference(self : SnapshotWriter, text : String) -> Unit {
  let id = self.ids.get_or_init(text, () => {
    let bytes = @utf8.encode(text)
    self.strings.write_leb128(bytes.length().reinterpret_as_uint())
    self.strings.write_bytesview(bytes)
    self.ids.length()
  })
  self.records.write_leb128(id.reinterpret_as_uint())
}

///|
fn SnapshotWriter::domains(
  self : SnapshotWriter,
  domains : Array[Domain],
) -> Unit {
  self.records.write_leb128(domains.length().reinterpret_as_uint())
  for d in domains {
    self.reference(d.name)
    self.records.write_byte(d.excluded.to_byte())
  }
}

///|
fn rule_flags(exception : Bool, specific : Bool) -> Int32 {
  exception.to_int() | (specific.to_int() << 1)
}

///|
/// Serialize active rules, including source line numbers, to MADB v1.
/// Import diagnostics and subscription completeness stay with the caller.
pub fn Engine::to_bytes(self : Engine) -> Bytes {
  let records = @buffer.Buffer()
  let writer : SnapshotWriter = {
    ids: Map([("", 0)]),
    strings: @buffer.Buffer(),
    records,
  }
  records.write_leb128(self.network_rules.length().reinterpret_as_uint())
  for r in self.network_rules {
    let (kind, body, right, sensitive) = match r.pattern {
      Plain(anchor, body, right, sensitive) => {
        let kind = match anchor {
          Anywhere => 0
          Start => 1
          Host => 2
        }
        (kind, body, right, sensitive)
      }
      Regex(body, sensitive, _) => (3, body, false, sensitive)
    }
    let party = match r.party {
      None => 0
      Some(FirstParty) => 1
      Some(ThirdParty) => 2
    }
    let flags = rule_flags(r.exception, r.is_specific) |
      (sensitive.to_int() << 2) |
      (right.to_int() << 3) |
      (kind << 4) |
      (party << 6)
    records.write_leb128(r.line.reinterpret_as_uint())
    records.write_byte(flags.to_byte())
    records.write_leb128(r.mask)
    writer.reference(body)
    writer.reference(r.host)
    writer.reference(r.prefix)
    writer.domains(r.domains)
  }
  records.write_leb128(self.cosmetic_rules.length().reinterpret_as_uint())
  for r in self.cosmetic_rules {
    records.write_leb128(r.line.reinterpret_as_uint())
    records.write_byte(rule_flags(r.exception, r.is_specific).to_byte())
    writer.reference(r.selector)
    writer.domains(r.domains)
  }
  let payload = @buffer.Buffer(
    capacity=5 + writer.strings.length() + records.length(),
  )
  payload.write_leb128((writer.ids.length() - 1).reinterpret_as_uint())
  payload.write_bytesview(writer.strings.to_bytes())
  payload.write_bytesview(records.to_bytes())
  let bytes = payload.to_bytes()
  let result = @buffer.Buffer(capacity=12 + bytes.length())
  result.write_bytesview(b"MADB\x00\x01\x00\x00")
  result.write_uint_be(snapshot_checksum(bytes))
  result.write_bytesview(bytes)
  result.to_bytes()
}

///|
priv suberror SnapshotFailure {
  BadSnapshot(SnapshotError)
}

///|
/// Counters bound work even when a tiny reference is repeated many times.
/// Never reserve an array using an unchecked count from the wire.
priv struct SnapshotReader {
  bytes : Bytes
  mut pos : Int32
  pool : Array[String]
  domain_lines : Array[Int32]
  mut next_id : Int32
  mut remaining_units : Int32
  mut remaining_domains : Int32
  regex_budget : Ref[Int32]
}

///|
fn SnapshotReader::byte(self : SnapshotReader) -> Int32 raise SnapshotFailure {
  guard self.pos < self.bytes.length() else { raise BadSnapshot(Truncated) }
  let b = self.bytes[self.pos]
  self.pos += 1
  b.to_int()
}

///|
/// All v1 integers fit in 31 bits. Reject overlong encodings, continuation
/// on byte five, and overflow before shifting anything into the sign bit.
fn SnapshotReader::uint(self : SnapshotReader) -> Int32 raise SnapshotFailure {
  let mut value = 0
  for shift = 0; shift <= 28; shift = shift + 7 {
    let b = self.byte()
    if (shift == 28 && b > 7) || (shift > 0 && b == 0) {
      raise BadSnapshot(CorruptPayload)
    }
    value = value | ((b & 127) << shift)
    if b < 128 {
      return value
    }
  }
  raise BadSnapshot(CorruptPayload)
}

///|
fn SnapshotReader::count(
  self : SnapshotReader,
  limit : Int32,
  width : Int32,
) -> Int32 raise SnapshotFailure {
  let n = self.uint()
  guard n <= limit else { raise BadSnapshot(CorruptPayload) }
  guard n <= (self.bytes.length() - self.pos) / width else {
    raise BadSnapshot(Truncated)
  }
  n
}

///|
fn SnapshotReader::read_pool(
  self : SnapshotReader,
) -> Unit raise SnapshotFailure {
  let count = self.count(1048576, 2)
  self.pool.reserve_capacity(count + 1)
  self.domain_lines.reserve_capacity(count + 1)
  let mut units = self.remaining_units
  let seen = @hashset.HashSet([], capacity=count)
  for _ in 0..<count {
    let size = self.count(3 * 65536, 1)
    guard size > 0 else { raise BadSnapshot(CorruptPayload) }
    let text = @utf8.decode(self.bytes[self.pos:self.pos + size]) catch {
      _ => raise BadSnapshot(CorruptPayload)
    }
    self.pos += size
    units -= text.length()
    guard units >= 0 && text.length() <= 65536 && seen.insert_and_check(text) else {
      raise BadSnapshot(CorruptPayload)
    }
    self.pool.push(text)
    self.domain_lines.push(0)
  }
}

///|
fn SnapshotReader::reference_id(
  self : SnapshotReader,
) -> Int32 raise SnapshotFailure {
  let id = self.uint()
  guard id <= self.next_id && id < self.pool.length() else {
    raise BadSnapshot(CorruptPayload)
  }
  if id == self.next_id {
    self.next_id += 1
  }
  self.remaining_units -= self.pool[id].length()
  guard self.remaining_units >= 0 else { raise BadSnapshot(CorruptPayload) }
  id
}

///|
fn SnapshotReader::reference(
  self : SnapshotReader,
) -> String raise SnapshotFailure {
  self.pool[self.reference_id()]
}

///|
fn SnapshotReader::domains(
  self : SnapshotReader,
  line : Int32,
  specific : Bool,
) -> Array[Domain] raise SnapshotFailure {
  let count = self.count(self.remaining_domains, 2)
  self.remaining_domains -= count
  let domains = Array(capacity=count.min(32768))
  let mut positive = false
  let mut length = 0
  for _ in 0..<count {
    let id = self.reference_id()
    let name = self.pool[id]
    let sign = self.byte()
    length += name.length() + sign + 1
    // The pool is unique. A nonzero line both certifies a validated DNS
    // key and detects duplicate entries on this physical line.
    let last = self.domain_lines[id]
    guard sign <= 1 && length <= 65536 && last != line else {
      raise BadSnapshot(CorruptPayload)
    }
    if last == 0 {
      guard valid_host(name, allow_single=true) && is_ascii_lowercase(name) else {
        raise BadSnapshot(CorruptPayload)
      }
    }
    self.domain_lines[id] = line
    if sign == 0 {
      positive = true
    }
    domains.push({ name, excluded: sign == 1, })
  }
  guard positive == specific else { raise BadSnapshot(CorruptPayload) }
  domains
}

///|
fn SnapshotReader::network_rule(
  self : SnapshotReader,
  previous : Int32,
) -> Rule raise SnapshotFailure {
  let line = self.uint()
  let flags = self.byte()
  let mask = self.uint().reinterpret_as_uint()
  // A zero mask can result from ordered type options in compile_list.
  guard line > previous && mask < BIT_GENERICBLOCK << 1 else {
    raise BadSnapshot(CorruptPayload)
  }
  let party = match flags >> 6 {
    0 => None
    1 => Some(FirstParty)
    2 => Some(ThirdParty)
    _ => raise BadSnapshot(CorruptPayload)
  }
  let is_specific = (flags & 2) != 0
  let sensitive = (flags & 4) != 0
  let right = (flags & 8) != 0
  let kind = (flags >> 4) & 3
  let body = self.reference()
  let host = self.reference()
  let prefix = self.reference()
  let pattern = if kind == 3 {
    guard !right && host.is_empty() && prefix.is_empty() else {
      raise BadSnapshot(CorruptPayload)
    }
    match compile_regex(body[:], sensitive, line, 1, budget=self.regex_budget) {
      Err(_) => raise BadSnapshot(InvalidRegex)
      Ok(pattern) => pattern
    }
  } else {
    let anchor = match kind {
      0 => Anywhere
      1 => Start
      _ => Host
    }
    guard !body.is_empty() &&
      !(right && body.has_suffix("^")) &&
      invalid_plain_unit(body[:], true) is None &&
      (sensitive || is_ascii_lowercase(body)) &&
      matches_index_hints(anchor, body, host, prefix) else {
      raise BadSnapshot(CorruptPayload)
    }
    Plain(anchor, body, right, sensitive)
  }
  let domains = self.domains(line, is_specific)
  {
    line,
    exception: (flags & 1) != 0,
    pattern,
    host,
    prefix,
    mask,
    party,
    domains,
    is_specific,
  }
}

///|
fn SnapshotReader::cosmetic_rule(
  self : SnapshotReader,
  previous : Int32,
) -> CosmeticRule raise SnapshotFailure {
  let line = self.uint()
  let flags = self.byte()
  let selector = self.reference()
  guard line > previous &&
    flags < 4 &&
    !selector.is_empty() &&
    selector[:].trim_by(c => c.is_whitespace()).length() == selector.length() &&
    !selector.contains_any(chars="\r\n") &&
    !unsupported_selector(selector[:]) else {
    raise BadSnapshot(CorruptPayload)
  }
  let is_specific = (flags & 2) != 0
  let domains = self.domains(line, is_specific)
  { line, selector, domains, is_specific, exception: (flags & 1) != 0, }
}

///|
fn SnapshotReader::engine(
  self : SnapshotReader,
) -> Engine raise SnapshotFailure {
  self.read_pool()
  let n = self.count(1048576, 7)
  let network = Array(capacity=n)
  let mut previous = 0
  for _ in 0..<n {
    let rule = self.network_rule(previous)
    previous = rule.line
    network.push(rule)
  }
  let m = self.count(1048576 - n, 4)
  let cosmetic = Array(capacity=m)
  previous = 0
  let mut i = 0
  for _ in 0..<m {
    let rule = self.cosmetic_rule(previous)
    // A physical line can only contribute one kind of rule.
    while i < n && network[i].line < rule.line {
      i += 1
    }
    guard i == n || network[i].line != rule.line else {
      raise BadSnapshot(CorruptPayload)
    }
    previous = rule.line
    cosmetic.push(rule)
  }
  guard self.pos == self.bytes.length() && self.next_id == self.pool.length() else {
    raise BadSnapshot(CorruptPayload)
  }
  build_engine(network, cosmetic)
}

///|
/// Verify and load MADB v1 without parsing subscription text. Rebuild all
/// indexes and recompile regexes using the same precheck as text import.
/// See docs/architecture.md for format limits and trust boundaries.
pub fn Engine::from_bytes(data : Bytes) -> Result[Engine, SnapshotError] {
  guard data.length() >= 12 else { return Err(Truncated) }
  guard data.has_prefix(b"MADB") else { return Err(InvalidMagic) }
  guard data[4] == 0 && data[5] == 1 else { return Err(UnsupportedVersion) }
  guard data[6] == 0 && data[7] == 0 else { return Err(CorruptPayload) }
  let checksum = (data[8].to_uint() << 24) |
    (data[9].to_uint() << 16) |
    (data[10].to_uint() << 8) |
    data[11].to_uint()
  guard snapshot_checksum(data[12:]) == checksum else {
    return Err(ChecksumMismatch)
  }
  let reader : SnapshotReader = {
    bytes: data,
    pos: 12,
    pool: [""],
    domain_lines: [0],
    next_id: 1,
    remaining_units: 67108864,
    remaining_domains: 2097152,
    regex_budget: Ref(1048576),
  }
  let engine = reader.engine() catch { BadSnapshot(err) => return Err(err) }
  Ok(engine)
}
