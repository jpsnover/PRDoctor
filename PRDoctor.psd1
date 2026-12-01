@{
    RootModule        = 'PRDoctor.psm1'
    ModuleVersion     = '0.1.0'
    GUID              = '6f0f6c1e-3a57-4d0b-9c3f-0d6f0e2b7a41'
    Author            = 'PRDoctor contributors'
    CompanyName       = 'Unknown'
    Copyright         = '(c) PRDoctor contributors. All rights reserved.'
    Description       = 'Diagnoses why a GitHub pull request cannot merge, finds the root cause, and emits fix steps. Diagnosis knowledge lives in a data rule pack harvested from PR history.'
    PowerShellVersion = '7.4'
    FunctionsToExport = @('Get-PRDiagnosis', 'Update-PRFixKnowledge', 'Test-PRDoctorRules')
    FormatsToProcess  = @('PRDoctor.format.ps1xml')
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    PrivateData       = @{
        PSData = @{
            Tags = @('GitHub', 'PullRequest', 'CI', 'Diagnostics')
        }
    }
}
