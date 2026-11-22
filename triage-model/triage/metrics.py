"""Classification metrics with numpy only (no sklearn needed)."""

from __future__ import annotations

import numpy as np


def softmax(logits: np.ndarray) -> np.ndarray:
    z = logits - logits.max(axis=1, keepdims=True)
    e = np.exp(z)
    return e / e.sum(axis=1, keepdims=True)


def confusion(y_true: np.ndarray, y_pred: np.ndarray, n: int) -> np.ndarray:
    cm = np.zeros((n, n), dtype=np.int64)
    np.add.at(cm, (y_true, y_pred), 1)
    return cm


def per_class(cm: np.ndarray) -> dict[str, np.ndarray]:
    tp = np.diag(cm).astype(float)
    support = cm.sum(axis=1).astype(float)
    predicted = cm.sum(axis=0).astype(float)
    precision = np.divide(tp, predicted, out=np.zeros_like(tp), where=predicted > 0)
    recall = np.divide(tp, support, out=np.zeros_like(tp), where=support > 0)
    f1 = np.divide(2 * precision * recall, precision + recall,
                   out=np.zeros_like(tp), where=(precision + recall) > 0)
    return {"precision": precision, "recall": recall, "f1": f1, "support": support}


def summary(y_true: np.ndarray, probs: np.ndarray) -> dict:
    """Accuracy, macro-F1 over classes present in y_true, and calibration error."""
    if len(y_true) == 0:
        return {"n": 0}
    n = probs.shape[1]
    pred = probs.argmax(1)
    cm = confusion(y_true, pred, n)
    pc = per_class(cm)
    present = pc["support"] > 0
    return {
        "n": int(len(y_true)),
        "accuracy": float((pred == y_true).mean()),
        "macro_f1": float(pc["f1"][present].mean()),
        "ece": ece(y_true, probs),
    }


def ece(y_true: np.ndarray, probs: np.ndarray, bins: int = 10) -> float:
    """Expected calibration error, 10 equal-width confidence bins."""
    conf = probs.max(1)
    correct = probs.argmax(1) == y_true
    edges = np.linspace(0, 1, bins + 1)
    total = 0.0
    for lo, hi in zip(edges[:-1], edges[1:]):
        m = (conf > lo) & (conf <= hi)
        if m.any():
            total += m.mean() * abs(correct[m].mean() - conf[m].mean())
    return float(total)


def pick_threshold(y_true: np.ndarray, probs: np.ndarray, target_acc: float) -> tuple[float, float, float]:
    """Lowest confidence cutoff whose accepted predictions reach `target_acc`.

    Returns (threshold, accuracy_on_accepted, coverage). Photos under the cutoff get
    "retake photo" in the app.
    """
    conf = probs.max(1)
    correct = probs.argmax(1) == y_true
    for t in np.round(np.arange(0.0, 1.0, 0.01), 2):
        keep = conf >= t
        if keep.sum() == 0:
            break
        acc = correct[keep].mean()
        if acc >= target_acc:
            return float(t), float(acc), float(keep.mean())
    return 0.99, float(correct[conf >= 0.99].mean()) if (conf >= 0.99).any() else 0.0, float((conf >= 0.99).mean())
