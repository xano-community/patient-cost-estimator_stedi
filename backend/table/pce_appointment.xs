// An upcoming visit to be financially cleared: a patient, a scheduled service (CPT),
// and a rendering provider. status tracks it through the queue.
table pce_appointment {
  auth = false
  schema {
    int id
    timestamp created_at?=now
    int patient_id {
      table = "pce_patient"
    }
    text provider_npi? {
      description = "Rendering provider NPI (validated against NPPES)"
    }
    text provider_name?
    text cpt_code
    text service_date {
      description = "Scheduled date of service (YYYY-MM-DD)"
    }
    enum place_of_service?="office" {
      values = ["office", "outpatient", "telehealth"]
    }
    enum status?="scheduled" {
      values = ["scheduled", "estimated", "cleared", "needs_action"]
    }
  }
  index = [
    {type: "primary", field: [{name: "id"}]}
    {type: "btree", field: [{name: "patient_id"}]}
    {type: "btree", field: [{name: "status"}]}
  ]
  guid = "scrpAdwqwiA-7xleQxfpAVQNqaQ"
}
