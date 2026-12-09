"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const node_test_1 = __importDefault(require("node:test"));
const strict_1 = __importDefault(require("node:assert/strict"));
const server_games_engine_1 = require("../server_games_engine");
const players = ['u1', 'u2', 'u3', 'u4'];
(0, node_test_1.default)('Okey hands are server generated and only the caller hand is returned', () => {
    const state = (0, server_games_engine_1.createGameState)('okey_classic', players);
    strict_1.default.equal(state.kind, 'okey');
    if (state.kind !== 'okey')
        return;
    strict_1.default.equal(state.hands[state.players[state.turnIndex]].length, 15);
    strict_1.default.equal(state.stock.length, 48);
    const fakeJokers = [...state.stock, ...Object.values(state.hands).flat()]
        .filter((tile) => tile.fake);
    strict_1.default.equal(fakeJokers.length, 2);
    strict_1.default.ok(fakeJokers.every((tile) => !tile.wild));
    const view = (0, server_games_engine_1.publicGameView)(state, state.players[0]);
    strict_1.default.ok(Array.isArray(view.ownHand));
    strict_1.default.equal('hands' in view, false);
    strict_1.default.equal('stock' in view, false);
});
(0, node_test_1.default)('101 turn requires drawing after the opening discard and advances after discard', () => {
    const state = (0, server_games_engine_1.createGameState)('okey_101', players);
    strict_1.default.equal(state.kind, 'okey');
    if (state.kind !== 'okey')
        return;
    const current = state.players[state.turnIndex];
    const hand = state.hands[current];
    strict_1.default.equal(hand.length, 22);
    (0, server_games_engine_1.applyGameAction)(state, current, { type: 'discard', tileId: hand[0].id });
    strict_1.default.equal(state.status, 'playing');
    strict_1.default.notEqual(state.players[state.turnIndex], current);
    const next = state.players[state.turnIndex];
    strict_1.default.throws(() => (0, server_games_engine_1.applyGameAction)(state, next, { type: 'discard', tileId: state.hands[next][0].id }));
    (0, server_games_engine_1.applyGameAction)(state, next, { type: 'draw_stock' });
    strict_1.default.equal(state.hands[next].length, 22);
    (0, server_games_engine_1.applyGameAction)(state, next, { type: 'discard', tileId: state.hands[next][0].id });
});
(0, node_test_1.default)('101 Okey deals 22 to the starter, 21 to the rest, and keeps 20 in stock', () => {
    const state = (0, server_games_engine_1.createGameState)('okey_101', players);
    strict_1.default.equal(state.kind, 'okey');
    if (state.kind !== 'okey')
        return;
    strict_1.default.equal(state.hands[state.players[state.turnIndex]].length, 22);
    strict_1.default.equal(state.stock.length, 20);
    strict_1.default.ok(state.players.filter((uid) => uid !== state.players[state.turnIndex])
        .every((uid) => state.hands[uid].length === 21));
});
(0, node_test_1.default)('101 Okey rejects under-101 opening and accepts a valid multi-meld opening', () => {
    const state = (0, server_games_engine_1.createGameState)('okey_101', players);
    strict_1.default.equal(state.kind, 'okey');
    if (state.kind !== 'okey')
        return;
    const current = state.players[state.turnIndex];
    const runs = [
        Array.from({ length: 13 }, (_, index) => ({ id: `r-${index}`, color: 0, value: index + 1, wild: false, fake: false })),
        Array.from({ length: 4 }, (_, index) => ({ id: `b-${index}`, color: 1, value: index + 1, wild: false, fake: false })),
    ];
    const lastTile = { id: 'last', color: 2, value: 13, wild: false, fake: false };
    state.hands[current] = [...runs.flat(), lastTile];
    state.phase = 'discard';
    strict_1.default.throws(() => (0, server_games_engine_1.applyGameAction)(state, current, {
        type: 'open_melds',
        melds: [runs[0].slice(0, 13).map((tile) => tile.id), runs[1].slice(0, 3).map((tile) => tile.id)],
    }), /101/);
    (0, server_games_engine_1.applyGameAction)(state, current, {
        type: 'open_melds',
        melds: runs.map((run) => run.map((tile) => tile.id)),
    });
    strict_1.default.equal(state.opened[current], true);
    strict_1.default.equal(state.hands[current].length, 1);
    strict_1.default.equal(state.tableMelds.length, 2);
    (0, server_games_engine_1.applyGameAction)(state, current, { type: 'discard', tileId: lastTile.id });
    strict_1.default.equal(state.status, 'finished');
    strict_1.default.equal(state.winnerUid, current);
});
(0, node_test_1.default)('101 Okey pair opening requires five valid pairs and table additions are checked', () => {
    const state = (0, server_games_engine_1.createGameState)('okey_101', players);
    strict_1.default.equal(state.kind, 'okey');
    if (state.kind !== 'okey')
        return;
    const current = state.players[state.turnIndex];
    const hand = [];
    for (let value = 1; value <= 5; value++) {
        hand.push({ id: `p-${value}-a`, color: 0, value, wild: false, fake: false }, { id: `p-${value}-b`, color: 0, value, wild: false, fake: false });
    }
    hand.push({ id: 'extra-1', color: 1, value: 1, wild: false, fake: false });
    hand.push({ id: 'extra-2', color: 1, value: 2, wild: false, fake: false });
    state.hands[current] = hand;
    state.phase = 'discard';
    const pairs = Array.from({ length: 5 }, (_, index) => [`p-${index + 1}-a`, `p-${index + 1}-b`]);
    (0, server_games_engine_1.applyGameAction)(state, current, { type: 'open_pairs', pairs });
    strict_1.default.equal(state.opened[current], true);
    strict_1.default.equal(state.tableMelds.length, 5);
    strict_1.default.throws(() => (0, server_games_engine_1.applyGameAction)(state, current, {
        type: 'add_to_meld', meldIndex: 0, tileId: 'extra-2',
    }), /çift grubuna/);
});
(0, node_test_1.default)('101 Okey lets an opened player replace a table joker with its exact tile', () => {
    const state = (0, server_games_engine_1.createGameState)('okey_101', players);
    strict_1.default.equal(state.kind, 'okey');
    if (state.kind !== 'okey')
        return;
    const current = state.players[state.turnIndex];
    const joker = { id: 'table-wild', color: 0, value: 2, wild: true, fake: false };
    const replacement = { id: 'red-2', color: 0, value: 2, wild: false, fake: false };
    const wrong = { id: 'blue-2', color: 1, value: 2, wild: false, fake: false };
    state.hands[current] = [replacement, wrong];
    state.opened[current] = true;
    state.phase = 'discard';
    state.tableMelds = [{
            tiles: [
                { id: 'red-1', color: 0, value: 1, wild: false, fake: false },
                joker,
                { id: 'red-3', color: 0, value: 3, wild: false, fake: false },
            ],
            wildAssignments: { [joker.id]: { color: 0, value: 2 } },
        }];
    strict_1.default.throws(() => (0, server_games_engine_1.applyGameAction)(state, current, {
        type: 'replace_wild', meldIndex: 0, wildTileId: joker.id, replacementTileId: wrong.id,
    }), /temsil ettiği/);
    (0, server_games_engine_1.applyGameAction)(state, current, {
        type: 'replace_wild', meldIndex: 0, wildTileId: joker.id, replacementTileId: replacement.id,
    });
    strict_1.default.ok(state.tableMelds[0].tiles.some((tile) => tile.id === replacement.id));
    strict_1.default.ok(state.hands[current].some((tile) => tile.id === joker.id && tile.wild));
});
(0, node_test_1.default)('Classic Okey accepts a full 14 tile hand grouped into legal runs', () => {
    const state = (0, server_games_engine_1.createGameState)('okey_classic', players);
    strict_1.default.equal(state.kind, 'okey');
    if (state.kind !== 'okey')
        return;
    const current = state.players[state.turnIndex];
    const indicator = state.indicator;
    const wildValue = indicator.value === 13 ? 1 : indicator.value + 1;
    const hand = [];
    for (const color of [0, 1]) {
        for (const value of [1, 2, 3, 4, 5, 6, 7]) {
            hand.push({ id: `test-${color}-${value}`, color, value, fake: false, wild: color === indicator.color && value === wildValue });
        }
    }
    state.hands[current] = hand;
    state.phase = 'discard';
    const discard = state.stock.pop();
    state.hands[current].push(discard);
    (0, server_games_engine_1.applyGameAction)(state, current, { type: 'discard', tileId: discard.id });
    strict_1.default.equal(state.status, 'finished');
    strict_1.default.equal(state.winnerUid, current);
});
(0, node_test_1.default)('Tavla initializes fifteen checkers per side and server rolls dice', () => {
    const state = (0, server_games_engine_1.createGameState)('tavla', ['a', 'b']);
    strict_1.default.equal(state.kind, 'tavla');
    if (state.kind !== 'tavla')
        return;
    strict_1.default.equal(state.points.reduce((sum, count) => sum + Math.max(count, 0), 0), 15);
    strict_1.default.equal(state.points.reduce((sum, count) => sum + Math.max(-count, 0), 0), 15);
    const current = state.players[state.turnIndex];
    (0, server_games_engine_1.applyGameAction)(state, current, { type: 'roll' });
    strict_1.default.equal(state.phase, state.status === 'playing' ? (state.dice.length ? 'move' : 'roll') : 'move');
    strict_1.default.ok(state.dice.every((die) => die >= 1 && die <= 6));
});
(0, node_test_1.default)('Tavla rejects moves from opponent checkers and preserves state', () => {
    const state = (0, server_games_engine_1.createGameState)('tavla', ['a', 'b']);
    strict_1.default.equal(state.kind, 'tavla');
    if (state.kind !== 'tavla')
        return;
    const current = state.players[state.turnIndex];
    if (state.phase === 'roll')
        (0, server_games_engine_1.applyGameAction)(state, current, { type: 'roll' });
    strict_1.default.throws(() => (0, server_games_engine_1.applyGameAction)(state, current, { type: 'move', from: -1, die: state.dice[0] }));
    strict_1.default.equal(state.status, 'playing');
});
(0, node_test_1.default)('Tavla enforces the higher die when only one die can be played', () => {
    const state = (0, server_games_engine_1.createGameState)('tavla', ['a', 'b']);
    strict_1.default.equal(state.kind, 'tavla');
    if (state.kind !== 'tavla')
        return;
    state.turnIndex = 0;
    state.phase = 'move';
    state.dice = [1, 6];
    state.points = Array(24).fill(0);
    state.points[0] = 1;
    state.borneOff = [14, 0];
    strict_1.default.throws(() => (0, server_games_engine_1.applyGameAction)(state, 'a', { type: 'move', from: 0, die: 1 }), /yüksek zarı/);
    (0, server_games_engine_1.applyGameAction)(state, 'a', { type: 'move', from: 0, die: 6 });
    strict_1.default.equal(state.status, 'finished');
    strict_1.default.equal(state.winnerUid, 'a');
});
(0, node_test_1.default)('game actions reject users who are out of turn', () => {
    const state = (0, server_games_engine_1.createGameState)('tavla', ['a', 'b']);
    const current = state.players[state.turnIndex];
    const other = state.players.find((player) => player !== current);
    strict_1.default.throws(() => (0, server_games_engine_1.applyGameAction)(state, other, { type: 'roll' }));
});
//# sourceMappingURL=server_games_engine.test.js.map