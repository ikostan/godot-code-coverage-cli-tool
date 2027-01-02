class_name InstrumentationSourceAnalyzer
extends RefCounted
## The entry point of the Source Analyzer. It runs the stages in the error
## precedence order of Contract §8:
##
## [br]1. configuration validation ([InstrumentationConfigValidator])
## [br]2. block tracker ([InstrumentationBlockTracker])
## [br]3. line classification ([InstrumentationLineClassifier])
## [br]4. function metadata ([InstrumentationFunctionExtractor])
##
## The first error stops the pipeline and is returned unchanged. So a block
## tracker error wins over a classification error, also when the classification
## error is on an earlier line.
##
## The source is analysed also when
## [member InstrumentationConfig.enable_instrumentation] is false.


## Returns an [AnalysisResult], or an [InstrumentationError] when the request or
## its source is refused. A null [param request] is refused as
## INVALID_CONFIGURATION with an empty script path. [param request] is not
## changed.
static func analyze(request: InstrumentationRequest) -> RefCounted:
	if request == null:
		return InstrumentationError.new(
			InstrumentationError.InstrumentationStatus.INVALID_CONFIGURATION, "", "request is null"
		)

	var config_error := InstrumentationConfigValidator.validate(request)
	if config_error != null:
		return config_error

	var tracked := InstrumentationBlockTracker.track(request)
	if tracked.error != null:
		return tracked.error

	var classified := InstrumentationLineClassifier.classify(tracked, request.script_path)
	if classified.error != null:
		return classified.error

	var result := AnalysisResult.new()
	result.script_path = request.script_path
	result.source_lines = tracked.source_lines
	result.classifications = classified.classifications
	result.line_states = tracked.line_states
	result.executable_lines = classified.executable_lines
	result.skipped_lines = classified.skipped_lines
	result.functions = InstrumentationFunctionExtractor.extract(tracked, request.config)
	return result
