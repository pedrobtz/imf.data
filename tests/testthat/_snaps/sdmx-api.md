# unsupported proxy schemes and auth methods are refused

    Code
      set_imf_proxy("https://proxy.example.com")
    Condition
      Error:
      ! Only http:// proxies are supported, not https://.

---

    Code
      set_imf_proxy("socks5://proxy.example.com")
    Condition
      Error:
      ! Only http:// proxies are supported, not socks5://.

---

    Code
      set_imf_proxy("http://")
    Condition
      Error:
      ! `url` must name the proxy host.

---

    Code
      set_imf_proxy("http://proxy.example.com", auth = "ntlm")
    Condition
      Error:
      ! Proxy authentication `auth = "ntlm"` is no longer supported; only "basic" is, since imf.data 0.3.0.

# proxy configuration validates credentials and ports

    Code
      set_imf_proxy("http://proxy.example.com", port = 70000)
    Condition
      Error:
      ! `port` must be a whole number between 1 and 65535.

---

    Code
      set_imf_proxy("http://proxy.example.com", username = "proxy-user")
    Condition
      Error:
      ! `username` and `password` must be supplied together.

---

    Code
      set_imf_proxy("http://proxy.example.com", auth = "bearer")
    Condition
      Error in `match.arg()`:
      ! 'arg' should be one of "basic", "digest", "digest_ie", "gssnegotiate", "ntlm", "any"

# request validation covers malformed scalar and filter inputs

    Code
      sdmx_request("")
    Condition
      Error:
      ! `path` must be one non-empty character value.

---

    Code
      sdmx_structure(agency_id = character())
    Condition
      Error:
      ! `agency_id` must be one non-empty character value.

---

    Code
      sdmx_data("CPI", filters = "COUNTRY=USA")
    Condition
      Error:
      ! `filters` must be a named list.

---

    Code
      sdmx_data("CPI", filters = list(COUNTRY = "USA", COUNTRY = "CAN"))
    Condition
      Error:
      ! Dimension names in `filters` must be unique.

---

    Code
      sdmx_data("CPI", filters = list(`BAD-NAME` = "USA"))
    Condition
      Error:
      ! Filter names may contain only letters, numbers, and underscores.

---

    Code
      sdmx_data("CPI", filters = list(COUNTRY = NA_character_))
    Condition
      Error:
      ! Every filter must contain one or more non-missing atomic values.

---

    Code
      sdmx_data("CPI", include_history = NA)
    Condition
      Error:
      ! `include_history` must be TRUE or FALSE.

# JSON responses must carry a JSON content type

    Code
      with_mock_api(reply("text/html"), sdmx_data("CPI"))
    Condition
      Error:
      ! IMF API returned content type 'text/html', not JSON.

---

    Code
      with_mock_api(reply("application/jsonp"), sdmx_data("CPI"))
    Condition
      Error:
      ! IMF API returned content type 'application/jsonp', not JSON.

---

    Code
      with_mock_api(reply("text/json"), sdmx_data("CPI"))
    Condition
      Error:
      ! IMF API returned content type 'text/json', not JSON.

---

    Code
      with_mock_api(function(req) zuhttp::zu_response(200L, body = "{}"), sdmx_data(
        "CPI"))
    Condition
      Error:
      ! IMF API returned content type '', not JSON.

# raw client validation is informative

    Code
      sdmx_structure("not-a-structure")
    Condition
      Error:
      ! `structure_type` must be one of: 'datastructure', 'metadatastructure', 'dataflow', 'metadataflow', 'provisionagreement', 'structureset', 'process', 'categorisation', 'dataconstraint', 'metadataconstraint', 'conceptscheme', 'codelist', 'categoryscheme', 'hierarchy', 'hierarchyassociation', 'agencyscheme', 'dataproviderscheme', 'dataconsumerscheme', 'organisationunitscheme', 'transformationscheme', 'rulesetscheme', 'userdefinedoperatorscheme', 'customtypescheme', 'namepersonalisationscheme', 'vtlmappingscheme', 'valuelist', 'structuremap', 'representationmap', 'conceptschememap', 'categoryschememap', 'organisationschememap', 'reportingtaxonomymap', '*'.

---

    Code
      sdmx_data("CPI", first_n_obs = 0)
    Condition
      Error:
      ! `first_n_obs` must be a positive whole number.

---

    Code
      sdmx_data("CPI", first_n_obs = 1, last_n_obs = 1)
    Condition
      Error:
      ! Use only one of `first_n_obs` and `last_n_obs`.

---

    Code
      sdmx_data("CPI", start_period = "January")
    Condition
      Error:
      ! `start_period` is not a supported SDMX period.

---

    Code
      sdmx_data("CPI", start_period = "2026-02-30")
    Condition
      Error:
      ! `start_period` is not a supported SDMX period.

---

    Code
      sdmx_data("CPI", updated_after = "2026-06-13")
    Condition
      Error:
      ! `updated_after` must be an RFC 3339 timestamp.

---

    Code
      sdmx_data("CPI", filters = list("USA"))
    Condition
      Error:
      ! Every element of `filters` must have a dimension name.

