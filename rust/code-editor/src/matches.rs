use crate::buffer::{CodeBuffer, CodeChange};
use crate::range::NsRange;
use crate::text::{composed, units};

/// The places of a search text in a buffer, found without regard to case.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CodeMatches {
    query: String,
    ranges: Vec<NsRange>,
}

fn fold(units: &[u16]) -> Vec<char> {
    char::decode_utf16(units.iter().copied()).map(|letter| letter.unwrap_or('\u{FFFD}')).flat_map(char::to_lowercase).collect()
}

impl CodeMatches {
    pub const LIMIT: usize = 5000;

    pub fn new(query: &str, buffer: &CodeBuffer) -> Self {
        Self { query: query.to_string(), ranges: Self::find(query, buffer.units(), 0, buffer.length()) }
    }

    pub fn query(&self) -> &str {
        &self.query
    }

    pub fn ranges(&self) -> &[NsRange] {
        &self.ranges
    }

    /// Searches only the lines a change touched, and moves the matches after it.
    pub fn replace(&mut self, change: CodeChange, buffer: &CodeBuffer) {
        if self.ranges.len() >= Self::LIMIT || self.query.encode_utf16().any(|unit| unit == 10) {
            return *self = Self::new(&self.query, buffer);
        }
        let lines = buffer.lines();
        let last = lines.line(change.location + change.inserted);
        let delta = change.inserted as i64 - change.removed as i64;
        let start = lines.offset(lines.line(change.location));
        let end = if last < lines.line_count() { lines.offset(last + 1) } else { buffer.length() };
        let first = self.ranges.partition_point(|range| range.location < start);
        let next = self.ranges.partition_point(|range| (range.location as i64) < end as i64 - delta);
        let found = Self::find(&self.query, buffer.units(), start, end);
        let count = found.len();
        self.ranges.splice(first..next.max(first), found);
        if delta != 0 {
            for range in &mut self.ranges[first + count..] {
                range.location = (range.location as i64 + delta) as usize;
            }
        }
        self.ranges.truncate(Self::LIMIT);
    }

    fn find(query: &str, text: &[u16], from: usize, to: usize) -> Vec<NsRange> {
        let wanted = fold(&units(query));
        let mut found = Vec::new();
        let mut start = from;
        while !wanted.is_empty() && found.len() < Self::LIMIT {
            let Some(range) = search(text, &wanted, start, to) else { break };
            found.push(range);
            start = range.max();
        }
        found
    }
}

/// The first place at or after `from` where the text, folded to lower case, holds `wanted` and ends inside `to`.
fn search(text: &[u16], wanted: &[char], from: usize, to: usize) -> Option<NsRange> {
    let mut at = from;
    while at < to {
        let end = composed(&text[..to], at).end;
        let _ = end;
        if (at == 0 || composed(&text[..to], at - 1).end <= at)
            && let Some(stop) = matches_at(text, wanted, at, to)
        {
            return Some(NsRange::new(at, stop - at));
        }
        at += 1;
    }
    None
}

fn matches_at(text: &[u16], wanted: &[char], at: usize, to: usize) -> Option<usize> {
    let mut index = at;
    let mut done = 0;
    while done < wanted.len() {
        if index >= to {
            return None;
        }
        let range = composed(&text[..to], index);
        let piece = fold(&text[index..range.end.min(to)]);
        if piece.len() > wanted.len() - done || piece != wanted[done..done + piece.len()] {
            return None;
        }
        done += piece.len();
        index = range.end.min(to);
    }
    Some(index)
}
