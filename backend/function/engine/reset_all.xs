// Clear all estimates and reset appointment statuses to "scheduled". Keeps plans,
// patients, and the fee schedule so the demo can be re-estimated cleanly.
function "engine/reset_all" {
  description = "Clear estimates and reset appointment statuses (keeps reference + patient data)"
  input {
  }
  stack {
    db.truncate pce_estimate { reset = true }
    db.query pce_appointment {
      return = { type: "list" }
    } as $appts
    foreach ($appts) {
      each as $a {
        db.patch pce_appointment {
          field_name = "id"
          field_value = $a.id
          data = { status: "scheduled" }
        } as $patched
      }
    }
  }
  response = { reset: true, appointments: $appts|count }
  guid = "fcXJP3QT6pe53tzTG8nY8niiq8g"
}
