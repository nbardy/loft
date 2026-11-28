//! Carry an expression's author span through WGSL string composition. Markers are
//! removed before Naga sees its input, so source edits cannot change module text.
use crate::program::ExpressionOrigin;
use loft_emit::provenance::{END, OPEN};
use loft_ir::{Sources, Span};

pub(crate) struct Map {
    pub shader: String,
    changes: Vec<(usize, Option<Span>)>,
}

impl Map {
    pub fn new(text: String) -> Self {
        let (mut shader, mut changes, mut active, mut input) = (String::with_capacity(text.len()), vec![], vec![], text.as_str());
        while let Some((code, next)) = input.split_once(OPEN) {
            shader.push_str(code);
            let (tag, rest) = next.split_once(END).expect("emitter closes markers");
            input = rest;
            match tag {
                "" => { active.pop(); }
                "!" => { shader.push(OPEN); continue; }
                s => {
                    let mut p = s.split(':');
                    active.push(Span {
                        file: p.next().unwrap().parse().unwrap(),
                        lo: p.next().unwrap().parse().unwrap(),
                        hi: p.next().unwrap().parse().unwrap(),
                    });
                }
            }
            changes.push((shader.len(), active.last().copied()));
        }
        shader.push_str(input);
        Self { shader, changes }
    }

    pub fn origin(&self, span: naga::Span) -> Option<Span> {
        let offset = span.to_range()?.start;
        let pos = self.changes.partition_point(|(at, _)| *at <= offset);
        self.changes.get(pos.checked_sub(1)?)?.1.filter(|s| s.file != Span::NONE.file)
    }

    pub fn expressions(&self, module: &naga::Module, src: &Sources) -> Vec<ExpressionOrigin> {
        let lines: Vec<Vec<usize>> = src.files.iter()
            .map(|(_, s)| std::iter::once(0).chain(s.match_indices('\n').map(|(i, _)| i + 1)).collect())
            .collect();
        let lines = &lines;
        module.functions.iter().flat_map(|(f, body)| {
            body.expressions.iter().filter_map(move |(id, _)| {
                let s = self.origin(body.expressions.get_span(id))?;
                let (file, start) = (s.file as usize, s.lo as usize);
                let line = lines[file].partition_point(|i| *i <= start);
                Some(ExpressionOrigin {
                    function: f.index(), expression: id.index(),
                    span: (src.files[file].0.clone(), line, 1 + start - lines[file][line - 1]),
                })
            })
        }).collect()
    }
}
