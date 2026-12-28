#![forbid(unsafe_code)]
use loom_runtime::{
    access::AccessHost,
    controls::{
        Point,
        actions::Tap,
        batch::{Input as Touch, TimedInput},
    },
    layout::{
        box_model::Size,
        engine::TextAnswer,
        page::{TextHost, TextItem},
    },
    model::Trust,
    page::{Page, Surface},
    session::Event,
};

const PAGE: &str = include_str!("fixtures/hit-shape.txt");

struct Host;

impl AccessHost for Host {}
impl TextHost for Host {
    fn text(&mut self, _: TextItem<'_>, _: f64) -> TextAnswer {
        TextAnswer {
            size: Size::default(),
            reusable: true,
        }
    }

    fn image(&mut self, _: &str) -> Size {
        Size::default()
    }
}

fn bytes(source: &str) -> Vec<u8> {
    let hex = source.trim_end();
    (0..hex.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&hex[i..i + 2], 16).unwrap())
        .collect()
}

fn clicks(points: &[(f64, f64)]) -> String {
    let data = bytes(PAGE);
    let surface = Surface {
        viewport: Size {
            width: 300.,
            height: 300.,
        },
        ..Surface::default()
    };
    let mut page = Page::open_bytes(&data, Trust::App, &[], &[], surface, &mut Host).unwrap();
    page.set_keeps_hovered(true);
    let tap = |_, local: Option<Point>, _| Tap {
        local: local.unwrap_or_default(),
        ..Tap::default()
    };
    let send = |page: &mut Page<'_>, inputs: &[Touch<'_>]| {
        let inputs: Vec<_> = inputs
            .iter()
            .map(|&event| TimedInput { time: 0., event })
            .collect();
        page.step_inputs(&[Event::Clock(0.)], &inputs, surface, &mut Host, tap)
            .unwrap();
    };
    for &(x, y) in points {
        let point = Point { x, y };
        let hover = |content_changed| Touch::Hover {
            point,
            leave_local: None,
            content_changed,
        };
        send(&mut page, &[hover(false)]);
        send(
            &mut page,
            &[
                hover(true),
                Touch::DragBegin { point },
                Touch::PressHandlerBegin {
                    point,
                    replacing: true,
                },
                Touch::ClickPress { point, clicks: 1 },
            ],
        );
        send(
            &mut page,
            &[
                Touch::PressHandlerEnd { point: Some(point) },
                Touch::DoubleTap { point, clicks: 1 },
                Touch::Release {
                    point,
                    window_local: None,
                    cancelled: false,
                },
            ],
        );
    }
    let session = page.snapshot().unwrap().session;
    session.values().text(session.state()[0]).unwrap()
}

#[test]
fn a_circle_takes_the_pointer_only_inside_the_circle_inscribed_in_its_frame() {
    assert_eq!(clicks(&[(30., 30.)]), " circle(30,30)");
    assert_eq!(clicks(&[(2., 2.), (58., 58.), (2., 58.), (58., 2.)]), "");
    assert_eq!(clicks(&[(8., 12.)]), " circle(8,12)");
    assert_eq!(clicks(&[(62., 2.)]), " plain(2,2)");
}

#[test]
fn a_circle_in_a_wide_frame_is_as_wide_as_the_shorter_side() {
    assert_eq!(clicks(&[(185., 30.), (255., 30.), (205., 12.)]), "");
    assert_eq!(clicks(&[(220., 12.)]), " wide(40,2)");
    assert_eq!(clicks(&[(201., 30.)]), " wide(21,20)");
}

#[test]
fn a_shape_that_follows_state_is_a_circle_while_the_state_says_so() {
    assert_eq!(clicks(&[(122., 2.)]), "");
    assert_eq!(clicks(&[(150., 30.)]), " flag(30,30)");
}

#[test]
fn the_corner_of_a_circle_reaches_what_lies_below_it() {
    assert_eq!(clicks(&[(2., 62.)]), " below(2,2)");
    assert_eq!(clicks(&[(30., 90.)]), " above(30,30)");
}
