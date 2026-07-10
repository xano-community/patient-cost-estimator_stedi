// One-call demo loader: two plans, a small fee schedule, four patients with distinct
// coverage situations, and five upcoming appointments. Idempotent — no-ops if plans
// already exist. This is the seed data a forker gets as a working demo, and what the
// user-flow tests run against.
//
// The seeded provider NPI (1245319599, "Laura Sample, MD") is a real CMS NPPES test
// NPI, so provider validation resolves for real against the free registry.
function "engine/seed_demo" {
  description = "Load demo plans, patients, fee schedule, and appointments (idempotent)"
  input {
  }
  stack {
    db.query pce_plan { return = { type: "count" } } as $plan_count
    conditional {
      if ($plan_count == 0) {
        db.add pce_plan {
          data = {
            payer_name: "Acme Health",
            plan_name: "Acme Health PPO",
            payer_id: "60054",
            individual_deductible: 1500,
            individual_oop_max: 6000,
            coinsurance_rate: 0.2,
            pcp_copay: 25,
            specialist_copay: 50,
            in_network: true,
            notes: "Traditional PPO; flat copays for office visits, deductible+coinsurance otherwise."
          }
        } as $ppo
        db.add pce_plan {
          data = {
            payer_name: "Summit Insurance",
            plan_name: "Summit HDHP",
            payer_id: "00192",
            individual_deductible: 3000,
            individual_oop_max: 7000,
            coinsurance_rate: 0.1,
            pcp_copay: 0,
            specialist_copay: 0,
            in_network: true,
            notes: "High-deductible health plan; deductible+coinsurance apply to all services."
          }
        } as $hdhp

        db.add pce_fee_schedule { data = { cpt_code: "99213", description: "Office/outpatient visit, established patient (level 3)", category: "office_visit", allowed_amount: 150, copay_basis: "pcp" } }
        db.add pce_fee_schedule { data = { cpt_code: "99204", description: "Office/outpatient visit, new patient (level 4)", category: "specialist_visit", allowed_amount: 300, copay_basis: "specialist" } }
        db.add pce_fee_schedule { data = { cpt_code: "45378", description: "Diagnostic colonoscopy", category: "procedure", allowed_amount: 1200, copay_basis: "none" } }
        db.add pce_fee_schedule { data = { cpt_code: "70553", description: "MRI brain without & with contrast", category: "imaging", allowed_amount: 1400, copay_basis: "none" } }
        db.add pce_fee_schedule { data = { cpt_code: "80053", description: "Comprehensive metabolic panel", category: "lab", allowed_amount: 60, copay_basis: "none" } }
        db.add pce_fee_schedule { data = { cpt_code: "99385", description: "Preventive visit, new patient (18-39)", category: "preventive", allowed_amount: 250, copay_basis: "none" } }

        db.add pce_patient {
          data = { first_name: "Ava", last_name: "Rivera", member_id: "APO1001", plan_id: $ppo.id, date_of_birth: "1986-04-12", coverage_active: true, deductible_met: 1500, oop_met: 1500, coverage_source: "seed" }
        } as $ava
        db.add pce_patient {
          data = { first_name: "Marcus", last_name: "Chen", member_id: "HDP2001", plan_id: $hdhp.id, date_of_birth: "1979-11-30", coverage_active: true, deductible_met: 200, oop_met: 200, coverage_source: "seed" }
        } as $marcus
        db.add pce_patient {
          data = { first_name: "Jordan", last_name: "Diaz", member_id: "APO1002", plan_id: $ppo.id, date_of_birth: "1991-07-08", coverage_active: false, deductible_met: 0, oop_met: 0, coverage_source: "seed" }
        } as $jordan
        db.add pce_patient {
          data = { first_name: "Priya", last_name: "Patel", member_id: "APO1003", plan_id: $ppo.id, date_of_birth: "1972-01-25", coverage_active: true, deductible_met: 1400, oop_met: 5900, coverage_source: "seed" }
        } as $priya

        db.add pce_appointment { data = { patient_id: $ava.id, provider_npi: "1245319599", provider_name: "Laura Sample, MD", cpt_code: "99213", service_date: "2026-07-20", place_of_service: "office", status: "scheduled" } }
        db.add pce_appointment { data = { patient_id: $marcus.id, provider_npi: "1245319599", provider_name: "Laura Sample, MD", cpt_code: "70553", service_date: "2026-07-21", place_of_service: "outpatient", status: "scheduled" } }
        db.add pce_appointment { data = { patient_id: $jordan.id, provider_npi: "1245319599", provider_name: "Laura Sample, MD", cpt_code: "99204", service_date: "2026-07-22", place_of_service: "office", status: "scheduled" } }
        db.add pce_appointment { data = { patient_id: $priya.id, provider_npi: "1245319599", provider_name: "Laura Sample, MD", cpt_code: "45378", service_date: "2026-07-23", place_of_service: "outpatient", status: "scheduled" } }
        db.add pce_appointment { data = { patient_id: $ava.id, provider_npi: "1245319599", provider_name: "Laura Sample, MD", cpt_code: "99385", service_date: "2026-07-24", place_of_service: "office", status: "scheduled" } }
      }
    }
    db.query pce_plan { return = { type: "count" } } as $plans
    db.query pce_patient { return = { type: "count" } } as $patients
    db.query pce_fee_schedule { return = { type: "count" } } as $fees
    db.query pce_appointment { return = { type: "count" } } as $appts
  }
  response = { plans: $plans, patients: $patients, fee_schedule: $fees, appointments: $appts }
  guid = "FSIw4cZBs7BYLjDIafsuEeLf9Pw"
}
