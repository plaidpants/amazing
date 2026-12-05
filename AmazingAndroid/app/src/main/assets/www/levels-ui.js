/* ============================================================================
 * Amazing 2D (Android) - 24-level stepper widgets (shared with the web port)
 * ============================================================================ */
'use strict';

// Classic Macintosh (1984) scroll-bar arrow, pointing up: 15 x 12 px outline (as in Amazing3D's wrist map).
const SCROLL_ARROW_UP_15X12 = [
    '.......#.......',
    '......#.#......',
    '.....#...#.....',
    '....#.....#....',
    '...#.......#...',
    '..#.........#..',
    '.#...........#.',
    '#####.....#####',
    '....#.....#....',
    '....#.....#....',
    '....#.....#....',
    '....#######....'
];

// The arrow turned on its side (12 wide x 15 tall); hollow, or filled while pressed / pointed at.
function scrollArrowSvg(pointsRight, filled) {
    let rects = '';
    for (let i = 0; i < SCROLL_ARROW_UP_15X12.length; i++) {
        const row = SCROLL_ARROW_UP_15X12[i];
        const first = row.indexOf('#'), last = row.lastIndexOf('#');
        for (let j = 0; j < row.length; j++) {
            const on = filled ? (j >= first && j <= last) : row[j] === '#';
            if (!on) continue;
            const x = pointsRight ? (SCROLL_ARROW_UP_15X12.length - 1 - i) : i;
            rects += `<rect x="${x}" y="${j}" width="1" height="1"/>`;
        }
    }
    return `<svg width="12" height="15" viewBox="0 0 12 15" fill="currentColor" shape-rendering="crispEdges" aria-hidden="true">${rects}</svg>`;
}

// Builds "Level [<] 7 [>]" inside `container`. get() returns the shown level (0-based), step(delta) changes it.
// Returns a refresh() function. At Level 1 / 24 the arrow box is left empty, the way an inactive 1984
// scroll bar shows no arrows.
function buildLevelStepper(container, get, step, bindPress) {
    container.innerHTML = '';
    const label = document.createElement('span');
    label.className = 'stepper-label';
    label.textContent = 'Level';
    const boxes = [];
    const num = document.createElement('span');
    num.className = 'stepper-num';
    let hot = -1;
    for (let b = 0; b < 2; b++) {
        const box = document.createElement('button');
        box.type = 'button';
        box.className = 'scroll-arrow-box';
        box.setAttribute('aria-label', b === 0 ? 'Previous level' : 'Next level');
        box.addEventListener('pointerenter', () => { hot = b; refresh(); });
        box.addEventListener('pointerleave', () => { hot = -1; refresh(); });
        bindPress(box, () => step(b === 0 ? -1 : 1));
        boxes.push(box);
    }
    container.append(label, boxes[0], num, boxes[1]);
    function refresh() {
        const lvl = get();
        num.textContent = String(lvl + 1);
        for (let b = 0; b < 2; b++) {
            const enabled = (b === 0) ? lvl > 0 : lvl < LAST_LEVEL;
            boxes[b].disabled = !enabled;
            boxes[b].innerHTML = enabled ? scrollArrowSvg(b === 1, hot === b) : '';
        }
    }
    refresh();
    return refresh;
}
