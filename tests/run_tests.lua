-- Test entry point. Run from the repository root:
--   lua tests/run_tests.lua
-- Coverage (requires luacov):
--   lua -lluacov tests/run_tests.lua && luacov && head -40 luacov.report.out

package.path = "./?.lua;./?/init.lua;" .. package.path

local framework = require("tests.framework")

local SPECS = {
    "tests.spec_helpers",
    "tests.spec_memory",
    "tests.spec_settings",
    "tests.spec_data_collection",
    "tests.spec_generator_control",
    "tests.spec_solar_tracker",
    "tests.spec_device_options",
    "tests.spec_serialization",
    "tests.spec_render",
}

for _, spec in ipairs(SPECS) do
    require(spec)
end

os.exit(framework.run() == 0 and 0 or 1)
