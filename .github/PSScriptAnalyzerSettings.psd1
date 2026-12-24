# PSScriptAnalyzer settings for CI. Errors and the remaining warnings fail the build.
@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        'PSAvoidUsingWriteHost',                        # the smoke test prints to the console on purpose
        'PSUseShouldProcessForStateChangingFunctions',  # internal helpers, not cmdlets
        'PSUseSingularNouns',
        'PSUseApprovedVerbs',
        'PSAvoidUsingEmptyCatchBlock',                  # best-effort console tweaks that may be unsupported
        'PSAvoidInvokingEmptyMembers',                  # Windows Terminal scheme keys are built from color names
        'PSReviewUnusedParameter'                       # callbacks share one signature
    )
}
