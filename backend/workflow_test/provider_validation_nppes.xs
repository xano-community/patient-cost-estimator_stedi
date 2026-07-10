// Live integration test: validate a real provider NPI against the free CMS NPPES
// registry. Credential-free, so this runs unattended and proves the integration
// end-to-end (NPI 1245319599 is a CMS test provider, "Laura Sample, MD").
workflow_test "provider_validation_nppes" {
  tags = ["integration", "nppes", "live"]
  stack {
    function.call "engine/validate_provider" {
      input = { npi: "1245319599" }
    } as $prov
    expect.to_be_true ($prov.valid)
    expect.to_equal ($prov.npi) { value = "1245319599" }
    expect.to_not_be_null ($prov.name)
  }
  guid = "NYtp5ninHszEqaDI5xyH304Hv18"
}
