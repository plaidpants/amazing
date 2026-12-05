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

// Builds "Label [<] value [>]" inside `container`. opts: label, names [previous, next] (for screen readers),
// text() -> the shown value, canStep(delta), step(delta), repeat (hold an arrow to keep stepping).
// Returns a refresh() function. A disabled arrow box is left empty, the way an inactive 1984 scroll bar
// shows no arrows.
function buildStepper(container, opts, bindPress) {
    container.innerHTML = '';
    const label = document.createElement('span');
    label.className = 'stepper-label';
    label.textContent = opts.label;
    const boxes = [];
    const num = document.createElement('span');
    num.className = 'stepper-num';
    let hot = -1;
    for (let b = 0; b < 2; b++) {
        const delta = (b === 0) ? -1 : 1;
        const box = document.createElement('button');
        box.type = 'button';
        box.className = 'scroll-arrow-box';
        box.setAttribute('aria-label', opts.names[b]);
        box.addEventListener('pointerenter', () => { hot = b; refresh(); });
        box.addEventListener('pointerleave', () => { hot = -1; refresh(); });
        let repeated = false, timer = null;
        if (opts.repeat) {
            const stop = () => { if (timer) { clearTimeout(timer); timer = null; } };
            box.addEventListener('pointerdown', () => {
                repeated = false;
                stop();
                const tick = () => {
                    if (!opts.canStep(delta)) { stop(); return; }
                    repeated = true;
                    opts.step(delta);
                    timer = setTimeout(tick, 70);
                };
                timer = setTimeout(tick, 450);
            });
            for (const ev of ['pointerup', 'pointercancel', 'lostpointercapture']) box.addEventListener(ev, stop);
        }
        bindPress(box, () => {
            if (repeated) { repeated = false; return; }
            opts.step(delta);
        });
        boxes.push(box);
    }
    container.append(label, boxes[0], num, boxes[1]);
    function refresh() {
        num.textContent = opts.text();
        for (let b = 0; b < 2; b++) {
            const enabled = opts.canStep(b === 0 ? -1 : 1);
            boxes[b].disabled = !enabled;
            boxes[b].innerHTML = enabled ? scrollArrowSvg(b === 1, hot === b) : '';
        }
    }
    refresh();
    return refresh;
}

// "Level [<] 7 [>]". get() returns the shown level (0-based), or -1 when the next maze is a custom one
// (shown as "Custom"; either arrow goes back to the levels). step(delta) changes it.
function buildLevelStepper(container, get, step, bindPress) {
    return buildStepper(container, {
        label: 'Level',
        names: ['Previous level', 'Next level'],
        text: () => (get() < 0 ? 'Custom' : String(get() + 1)),
        canStep: (d) => {
            const lvl = get();
            return lvl < 0 || (d < 0 ? lvl > 0 : lvl < LAST_LEVEL);
        },
        step
    }, bindPress);
}

// The custom maze settings shown in the Custom dialog, one row of radio choices each (see buildCustomConfig).
// `needs` greys a row out while that other setting is Off.
const CUSTOM_CHOICES = [
    { key: 'twist', label: 'Twists', options: ['Low', 'Medium', 'High'] },
    { key: 'route', label: 'Route', options: ['Short', 'Normal', 'Long'] },
    { key: 'loops', label: 'Loops', options: ['None', 'Few', 'Many'] },
    { key: 'crossroads', label: 'Crossroads', options: ['Off', 'Few', 'Many'] },
    { key: 'over', label: 'Overpasses', options: ['Off', 'Few', 'Some', 'Many'] },
    { key: 'upper', label: 'Upper paths', options: ['Off', 'Some', 'Lots', 'Mostly'] },
    { key: 'ramps', label: 'Ramps', options: ['Few', 'Some', 'Many'], needs: 'upper' },
    { key: 'upperOver', label: 'Upper overpasses', options: ['Off', 'On'], needs: 'upper' }
];

// Fills `container` with the custom maze form: Rows and Columns steppers, then the CUSTOM_CHOICES rows.
// Edits `settings` in place; maxRows / maxCols cap the size. Returns refresh().
function buildCustomMazeForm(container, settings, maxRows, maxCols, bindPress) {
    container.innerHTML = '';
    const refreshers = [];
    const refresh = () => refreshers.forEach((f) => f());

    const sizeRow = document.createElement('div');
    sizeRow.className = 'custom-size-row';
    for (const [key, label, max, plural] of [['rows', 'Rows', maxRows, 'rows'], ['cols', 'Columns', maxCols, 'columns']]) {
        settings[key] = Math.max(CUSTOM_MIN_SIZE, Math.min(max, settings[key]));
        const st = document.createElement('div');
        st.className = 'level-stepper custom-stepper';
        sizeRow.appendChild(st);
        refreshers.push(buildStepper(st, {
            label,
            names: ['Fewer ' + plural, 'More ' + plural],
            text: () => String(settings[key]),
            canStep: (d) => (d < 0 ? settings[key] > CUSTOM_MIN_SIZE : settings[key] < max),
            step: (d) => {
                settings[key] = Math.max(CUSTOM_MIN_SIZE, Math.min(max, settings[key] + d));
                refresh();
            },
            repeat: true
        }, bindPress));
    }
    container.appendChild(sizeRow);

    const grid = document.createElement('div');
    grid.className = 'custom-choices';
    for (const ch of CUSTOM_CHOICES) {
        const name = document.createElement('span');
        name.className = 'custom-choice-label';
        name.textContent = ch.label;
        const row = document.createElement('div');
        row.className = 'custom-choice-options';
        row.setAttribute('role', 'radiogroup');
        row.setAttribute('aria-label', ch.label);
        const buttons = ch.options.map((text, i) => {
            const btn = document.createElement('button');
            btn.type = 'button';
            btn.className = 'custom-choice';
            btn.setAttribute('role', 'radio');
            const dot = document.createElement('span');
            dot.className = 'custom-radio';
            const txt = document.createElement('span');
            txt.textContent = text;
            btn.append(dot, txt);
            bindPress(btn, () => {
                settings[ch.key] = i;
                refresh();
            });
            row.appendChild(btn);
            return btn;
        });
        grid.append(name, row);
        refreshers.push(() => {
            const off = !!ch.needs && !settings[ch.needs];
            name.classList.toggle('off', off);
            buttons.forEach((btn, i) => {
                const on = settings[ch.key] === i;
                btn.classList.toggle('checked', on);
                btn.setAttribute('aria-checked', on ? 'true' : 'false');
                btn.disabled = off;
            });
        });
    }
    container.appendChild(grid);
    refresh();
    return refresh;
}
