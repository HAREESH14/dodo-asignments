# Runtime evidence

Do not add fabricated screenshots. After running `scripts/demo.sh`, capture:

1. `kubectl get pods -n payments -o wide` as `pods-running.png`.
2. The expected `nginx:latest` Kyverno rejection as `policy-reject-insecure.png`.

The negative-test manifest is safe to retain because it has no secrets and is
never accepted by the admission policy.
