// Parse a CMS NPPES NPI Registry response into a compact provider record.
// Pure (no network) so it is unit-testable against NPPES's documented shape.
// Doc source: https://npiregistry.cms.hhs.gov/api/  (version 2.1)
//   Top level: { result_count, results: [ { number, enumeration_type,
//               basic: { first_name, last_name, credential, status, ... },
//               taxonomies: [ { code, desc, primary, ... } ] } ] }
function "engine/normalize_nppes" {
  description = "Normalize an NPPES NPI Registry response into { valid, name, specialty, status } (pure, unit-tested)"
  input {
    json body { description = "The raw NPPES /api response object" }
  }
  stack {
    var $count { value = $input.body|get:"result_count" }
    var $valid { value = false }
    var $name { value = "" }
    var $specialty { value = "" }
    var $status { value = "" }

    conditional {
      if ($count != null && $count > 0) {
        var $results { value = $input.body|get:"results" }
        var $first { value = $results|first }
        var $basic { value = $first|get:"basic" }
        var.update $valid { value = true }
        var.update $name { value = ($basic|get:"first_name") ~ " " ~ ($basic|get:"last_name") }
        var.update $status { value = $basic|get:"status" }

        var $taxonomies { value = $first|get:"taxonomies" }
        conditional {
          if ($taxonomies != null && ($taxonomies|count) > 0) {
            var $primary { value = $taxonomies|first }
            var.update $specialty { value = $primary|get:"desc" }
          }
        }
      }
    }
  }
  response = {
    valid: $valid,
    name: $name,
    specialty: $specialty,
    status: $status
  }

  test "valid NPI returns provider name + specialty (NPPES docs example)" {
    input = {
      body: {
        result_count: 1,
        results: [
          {
            number: "1245319599",
            enumeration_type: "NPI-1",
            basic: { first_name: "LAURA", last_name: "SAMPLE", credential: "MD", status: "A" },
            taxonomies: [ { code: "207Q00000X", desc: "Family Medicine", primary: true, state: "VA" } ]
          }
        ]
      }
    }
    expect.to_equal ($response.valid) { value = true }
    expect.to_equal ($response.name) { value = "LAURA SAMPLE" }
    expect.to_equal ($response.specialty) { value = "Family Medicine" }
  }

  test "unknown NPI returns not valid" {
    input = { body: { result_count: 0, results: [] } }
    expect.to_equal ($response.valid) { value = false }
    expect.to_equal ($response.name) { value = "" }
  }
  guid = "kTPLMBNy0bsHvEb0zZaTPgqHhbg"
}
