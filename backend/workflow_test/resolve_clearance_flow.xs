// User-flow test: after estimates run, a front-desk user works a queue item to
// "cleared". Seeds + estimates via the real API/engine, then drives resolve.
workflow_test "resolve_clearance_flow" {
  tags = ["queue", "user-flow"]
  stack {
    api.call "seed" verb=POST {
      api_group = "PatientCostEstimator"
    } as $seed

    function.call "engine/estimate_all" {
      input = { high_cost_threshold: 400 }
    } as $run

    function.call "engine/list_queue" {
      input = {}
    } as $queue
    var $first { value = $queue|first }
    expect.to_not_be_null ($first)

    function.call "engine/resolve" {
      input = { appointment_id: $first.appointment_id, status: "cleared" }
    } as $resolved
    expect.to_equal ($resolved.status) { value = "cleared" }
  }
  guid = "afp9TuS451cClJNGMb1mE4y35cs"
}
