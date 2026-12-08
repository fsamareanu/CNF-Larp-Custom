param([string]$Patch)

Update-LarpDilihShutdownReportPatch $Patch 'crate::bufahead::report_at_exit();' 'crate::copyslab::report_at_exit();'
