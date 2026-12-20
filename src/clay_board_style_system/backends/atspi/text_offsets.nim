import std/[algorithm, options, unicode]
import ../../runtime/ui_root

type
  AtspiTextIndex* = object
    text: string
    starts: seq[int]
    runes: seq[Rune]

proc indexAtspiText*(text: string): AtspiTextIndex =
  result.text = text
  var byteIndex = 0
  for rune in text.runes:
    result.starts.add byteIndex
    result.runes.add rune
    byteIndex += rune.size()
  result.starts.add byteIndex

proc count*(text: AtspiTextIndex): int =
  text.runes.len

proc characterOffset*(text: AtspiTextIndex; byteIndex: int): int =
  clamp(text.starts.upperBound(byteIndex) - 1, 0, text.count)

proc byteRange*(text: AtspiTextIndex; first, last: int): Option[tuple[first, last: int]] =
  let stop = if last == -1: text.count else: last
  if first >= 0 and stop >= first and stop <= text.count:
    result = some((text.starts[first], text.starts[stop]))

proc slice*(text: AtspiTextIndex; first, last: int): string =
  let bounds = text.byteRange(first, last)
  if bounds.isSome:
    result = text.text[bounds.get.first ..< bounds.get.last]

proc characterAt*(text: AtspiTextIndex; index: int): int32 =
  if index >= 0 and index < text.count: text.runes[index].int32 else: 0

proc wordRune(rune: Rune): bool =
  let code = rune.int32
  rune.isAlpha or rune.isCombining or (code >= 48 and code <= 57) or code == 95

proc sentenceEnd(rune: Rune): bool =
  rune.int32 in [46'i32, 33, 63, 0x3002, 0xff01, 0xff1f]

proc segment*(
    text: AtspiTextIndex; offset, unit: int; shift = 0; endDelimited = false
): tuple[value: string, first, last: int] =
  ## Character, word, sentence, hard line or paragraph.
  if offset < 0 or offset > text.count or unit notin 0..4:
    return ("", -1, -1)
  if unit == 0:
    let start = offset + shift
    if start in 0 ..< text.count:
      return (text.slice(start, start + 1), start, start + 1)
    return ("", offset, offset)
  var boundaries = @[0]
  var sentencePending = false
  for index in 1 ..< text.count:
    let before = text.runes[index - 1]
    let after = text.runes[index]
    let boundary = case unit
      of 1:
        if endDelimited: before.wordRune and not after.wordRune
        else: not before.wordRune and after.wordRune
      of 2:
        if endDelimited:
          before.sentenceEnd and not after.sentenceEnd
        else:
          sentencePending = sentencePending or before.sentenceEnd or before.int32 == 10
          if sentencePending and not (after.isWhiteSpace or after.sentenceEnd):
            sentencePending = false
            true
          else:
            false
      else:
        if endDelimited: after.int32 == 10
        else: before.int32 == 10
    if boundary:
      boundaries.add index
  if text.count > 0:
    boundaries.add text.count
  let index = boundaries.upperBound(offset) - 1 + shift
  if index >= 0 and index < boundaries.high:
    let first = boundaries[index]
    let last = boundaries[index + 1]
    return (text.slice(first, last), first, last)
  ("", offset, offset)

proc selection*(
    text: AtspiTextIndex; state: AccessibleTextState
): tuple[first, last: int] =
  (text.characterOffset(min(state.first, state.last)),
    text.characterOffset(max(state.first, state.last)))

proc changedText*(before, after: AtspiTextIndex): tuple[
    offset, removedCount, insertedCount: int; removed, inserted: string
] =
  let limit = min(before.count, after.count)
  while result.offset < limit and before.runes[result.offset] == after.runes[result.offset]:
    inc result.offset
  var suffix = 0
  while suffix < limit - result.offset and
      before.runes[before.count - 1 - suffix] == after.runes[after.count - 1 - suffix]:
    inc suffix
  result.removedCount = before.count - result.offset - suffix
  result.insertedCount = after.count - result.offset - suffix
  result.removed = before.slice(result.offset, before.count - suffix)
  result.inserted = after.slice(result.offset, after.count - suffix)
