const express = require('express');
const { RecommendationEngine, SIGNAL_WEIGHTS } = require('../services/recommendationEngine');

const router = express.Router();
const engine = new RecommendationEngine();

router.get('/signals', (_req, res) => {
  res.json({ ok: true, weights: SIGNAL_WEIGHTS });
});

router.post('/items', (req, res) => {
  const item = engine.upsertItem(req.body || {});
  if (!item) return res.status(400).json({ ok: false, error: 'id is required' });
  res.json({ ok: true, item });
});

router.post('/feedback', async (req, res) => {
  try {
    const result = await engine.recordFeedback(req.body || {});
    res.json(result);
  } catch (err) {
    res.status(400).json({ ok: false, error: err.message });
  }
});

router.get('/feed/:userId', async (req, res) => {
  try {
    const feed = await engine.getFeed(req.params.userId, req.query.limit);
    res.json({ ok: true, ...feed });
  } catch (err) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

module.exports = { router, engine };
