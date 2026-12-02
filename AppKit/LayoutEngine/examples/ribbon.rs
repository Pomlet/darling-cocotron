// Times layout passes over a ribbon-like window: rows of groups of buttons laid out with
// required pins and optional intrinsic sizes. Run with `cargo run --release --example ribbon`.

use std::time::Instant;

use pomlet_layout::{Engine, REQUIRED, Relation, Symbol};


struct Frame {
    x: Symbol,
    y: Symbol,
    width: Symbol,
    height: Symbol,
}

fn frame(engine: &mut Engine, owner: usize) -> Frame {
    Frame {
        x: engine.variable((owner, 0)),
        y: engine.variable((owner, 1)),
        width: engine.variable((owner, 2)),
        height: engine.variable((owner, 3)),
    }
}

// One pass: the window is `width` wide; `hidden` groups take no part.
fn pass(engine: &mut Engine, width: f64, hidden: usize) -> f64 {
    let (groups, buttons) = size();
    use Relation::*;
    engine.begin();
    let root = frame(engine, 1);
    engine.declare((1, 0), &[(root.x, 1.0)], 0.0, Equal, REQUIRED);
    engine.declare((1, 1), &[(root.y, 1.0)], 0.0, Equal, REQUIRED);
    engine.declare((1, 2), &[(root.width, 1.0)], -width, Equal, REQUIRED);
    engine.declare((1, 3), &[(root.height, 1.0)], -120.0, Equal, REQUIRED);
    let mut previous: Option<Frame> = None;
    for group in hidden..groups {
        let owner = 100 + group * 100;
        let g = frame(engine, owner);
        let mut n = 0;
        let mut declare = |engine: &mut Engine, terms: &[(Symbol, f64)], constant: f64, relation, priority| {
            engine.declare((owner, n), terms, constant, relation, priority);
            n += 1;
        };
        declare(engine, &[(g.y, 1.0), (root.y, -1.0)], -4.0, Equal, REQUIRED);
        declare(engine, &[(g.height, 1.0), (root.height, -1.0)], 8.0, Equal, REQUIRED);
        match &previous {
            Some(p) => declare(engine, &[(g.x, 1.0), (p.x, -1.0), (p.width, -1.0)], -6.0, Equal, REQUIRED),
            None => declare(engine, &[(g.x, 1.0), (root.x, -1.0)], -6.0, Equal, REQUIRED),
        }
        declare(engine, &[(g.width, 1.0)], -40.0, GreaterOrEqual, REQUIRED);
        let mut last: Option<Frame> = None;
        for button in 0..buttons {
            let owner = owner + 1 + button;
            let b = frame(engine, owner);
            let mut n = 0;
            let mut declare = |engine: &mut Engine, terms: &[(Symbol, f64)], constant: f64, relation, priority| {
                engine.declare((owner, n), terms, constant, relation, priority);
                n += 1;
            };
            match &last {
                Some(l) => declare(engine, &[(b.x, 1.0), (l.x, -1.0), (l.width, -1.0)], -2.0, Equal, REQUIRED),
                None => declare(engine, &[(b.x, 1.0), (g.x, -1.0)], -4.0, Equal, REQUIRED),
            }
            declare(engine, &[(b.y, 1.0), (g.y, -1.0)], -((button % 3) as f64) * 30.0 - 4.0, Equal, REQUIRED);
            declare(engine, &[(b.height, 1.0)], -26.0, Equal, REQUIRED);
            let intrinsic = 30.0 + (button * 7 % 40) as f64;
            declare(engine, &[(b.width, 1.0)], -intrinsic, LessOrEqual, 250.0);
            declare(engine, &[(b.width, 1.0)], -intrinsic, GreaterOrEqual, 750.0);
            declare(engine, &[(b.width, 1.0)], -16.0, GreaterOrEqual, REQUIRED);
            last = Some(b);
        }
        let l = last.unwrap();
        declare(engine, &[(g.x, 1.0), (g.width, 1.0), (l.x, -1.0), (l.width, -1.0)], -4.0, Equal, REQUIRED);
        previous = Some(g);
    }
    let p = previous.unwrap();
    engine.declare((2, 0), &[(root.width, 1.0), (p.x, -1.0), (p.width, -1.0)], -6.0, GreaterOrEqual, REQUIRED);
    engine.declare((2, 1), &[(root.width, 1.0), (p.x, -1.0), (p.width, -1.0)], -6.0, Equal, 500.0);
    assert!(engine.solve().is_ok());
    engine.value(p.width)
}

// Groups and buttons per group, from the command line (default 20 20).
fn size() -> (usize, usize) {
    let mut args = std::env::args().skip(1).map(|a| a.parse().expect("a number"));
    (args.next().unwrap_or(20), args.next().unwrap_or(20))
}

fn time(label: &str, runs: usize, mut f: impl FnMut(usize)) {
    let start = Instant::now();
    for i in 0..runs {
        f(i);
    }
    println!("{label}: {:.1} µs per pass", start.elapsed().as_secs_f64() * 1e6 / runs as f64);
}

// Wide enough for every button at its intrinsic width.
fn width() -> f64 {
    let (groups, buttons) = size();
    (groups * (buttons * 72 + 20)) as f64
}

fn main() {
    let mut engine = Engine::new();
    time("first pass", 1, |_| {
        pass(&mut engine, width(), 0);
    });
    time("unchanged pass", 200, |_| {
        pass(&mut engine, width(), 0);
    });
    time("window resize", 200, |i| {
        pass(&mut engine, width() * 0.8 + (i % 50) as f64 * 20.0, 0);
    });
    time("group hidden and shown", 200, |i| {
        pass(&mut engine, width(), i % 2);
    });
    time("from scratch", 20, |_| {
        let mut fresh = Engine::new();
        pass(&mut fresh, width(), 0);
    });
}
