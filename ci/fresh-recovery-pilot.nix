# Explicit diagnostic retry request. Existing scopes remain available manually.
# Retry only the three public component-header failures after XNU repair.
[
  { family = "research"; scope = "component-header-retry"; }
]
