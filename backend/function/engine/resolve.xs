// Work a queue item: set an appointment's clearance status (e.g. mark a reviewed
// high-cost or needs-action visit as cleared).
function "engine/resolve" {
  description = "Set an appointment's financial-clearance status"
  input {
    int appointment_id
    text status?="cleared" {
      description = "cleared | needs_action | estimated | scheduled"
    }
  }
  stack {
    db.get pce_appointment {
      field_name = "id"
      field_value = $input.appointment_id
    } as $appt
    precondition ($appt != null) {
      error_type = "notfound"
      error = "Appointment not found"
    }
    db.patch pce_appointment {
      field_name = "id"
      field_value = $input.appointment_id
      data = { status: $input.status }
    } as $updated
  }
  response = $updated
  guid = "5R3sQBIM8k-kFAdiIi-BtQ_TQSY"
}
