# Benchmark de latence — german-credit, modèle v9

1000 appels par backend, après 10 appels de chauffe · x86_64 · Python 3.12.15

| Backend | P50 (ms) | P95 (ms) | P99 (ms) |
|---|---|---|---|
| sklearn_pipeline | 3.463 | 3.991 | 8.349 |
| onnx_python | 0.083 | 0.097 | 0.103 |
| onnx_batch_100 | 0.305 | 0.330 | 0.358 |

Accélération ONNX vs scikit-learn (P50, 1 ligne) : x41.7
