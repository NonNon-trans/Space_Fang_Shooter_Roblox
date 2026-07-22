--!strict

export type ValidationResult = {
	Passed: number,
	Failed: number,
	Total: number,
	Failures: { string },
	Metrics: { [string]: number },
}

local ValidationResult = {}

function ValidationResult.Make(
	total: number,
	failures: { string },
	metrics: { [string]: number }?
): ValidationResult
	local resultMetrics = metrics or {}
	table.freeze(failures)
	table.freeze(resultMetrics)
	return table.freeze({
		Passed = total - #failures,
		Failed = #failures,
		Total = total,
		Failures = failures,
		Metrics = resultMetrics,
	})
end

return table.freeze(ValidationResult)
