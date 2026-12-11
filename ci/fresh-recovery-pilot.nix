# Explicit focused recovery request. All older scopes remain manually callable.
# malloc passed both replicas; retry only dispatch after generator permission repair.
[
  { family = "research"; scope = "dispatch-header-retry"; }
]
