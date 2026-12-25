"""Inspect host keyboard-layout-guide traces from KeyboardHost --measure-presentation."""

import argparse
import itertools
import statistics
from pathlib import Path


def openings(path):
    current = None
    for line in path.read_text().splitlines():
        stamp, event, height = line.split()
        if event == 'focus':
            if current is not None:
                yield current
            start, current = float(stamp), []
        elif current is not None:
            current.append((float(stamp) - start, event, float(height)))
    if current is not None:
        yield current


def score(rows, heights):
    # Ignore keyboard dismissal at the end of the first two recordings.
    notices = [(t, h) for t, event, h in rows if event == 'shown']
    if not notices or notices[-1][1] not in heights:
        raise ValueError(f'Incomplete opening or wrong keyboard height, got {notices}')
    end, height = notices[-1]
    targets = [h for t, event, h in rows if event == 'target' and t <= end+5]
    changes = [h for h, _ in itertools.groupby(targets)]
    if not changes or changes[-1] != height:
        raise ValueError(f'Incomplete opening or wrong keyboard height, got {changes}')
    # UIKit can post didShow at the start of the spring. Keep sampling
    # until the next target (dismissal), even when didShow arrived early.
    stop = next((t for t, event, _ in rows if event == 'target' and t > end+5), float('inf'))
    frames = [(t, h) for t, event, h in rows if event == 'frame' and t < stop]
    if len(frames) < 3 or abs(frames[-1][1]-height) > 1:
        raise ValueError('Missing presentation frames or incorrect settled height')
    settled = next(t for t, h in frames if abs(h-height) <= 1)
    # Keep the sampling interval paired with the largest upward step. A
    # long gap in display-link callbacks can hide an otherwise smooth rise.
    rise, interval = max((b-a, end_time-start_time)
                         for (start_time, a), (end_time, b) in zip(frames, frames[1:]))
    return changes, (next(t for t, event, h in rows if event == 'target' and h == height),
                     settled, rise, interval)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--height', type=float, action='append', required=True)
    parser.add_argument('files', type=Path, nargs='+')
    args = parser.parse_args()
    groups = {'first': [], 'repeat': []}
    for path in args.files:
        trials = list(openings(path))
        if len(trials) != 3:
            raise ValueError(f'{path} expected three openings')
        for i, trial in enumerate(trials):
            targets, stats = score(trial, args.height)
            group = 'first' if i == 0 else 'repeat'
            groups[group].append(stats)
            print(path.name, group, targets, *(round(v, 1) for v in stats))
    for name, trials in groups.items():
        print(name, len(trials), 'median target_ms within_1pt_ms largest_step_pt step_interval_ms',
              *(round(statistics.median(column), 1) for column in zip(*trials)))


if __name__ == '__main__':
    main()
