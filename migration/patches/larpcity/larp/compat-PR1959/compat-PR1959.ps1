function Merge-LarpAsyncRegistration {
    param([string]$Source)
    # Register pending queue work before publication. The worker drops this
    # token outside the queue lock only after Host submission (including its
    # own STARTED publication) or an abort. Pending retirements then have
    # the same synchronization contract as inline submitters.
    $Source = Set-LarpUniqueText $Source 'VecDeque<(u64, bool, QueueOp)>' 'VecDeque<(u64, Option<crate::host::ActiveGuard>, QueueOp)>'
    $Source = Set-LarpUniqueText $Source '    ensure_async_worker();' "    ensure_async_worker();`n    let registration = tracks_work.then(crate::host::enter_submit_guard);"
    $Source = Set-LarpUniqueText $Source 'st.ops.push_back((seq, tracks_work, op));' 'st.ops.push_back((seq, registration, op));'
    $Source = Set-LarpUniqueText $Source 'let (seq, tracks_work, op) =' 'let (seq, registration, op) ='
    $drop = @'
        if let Some(registration) = registration {
            drop(registration);
            ASYNC_PENDING_WORK.fetch_sub(1, Ordering::AcqRel);
        }
'@
    $old = @'
        if tracks_work {
            ASYNC_PENDING_WORK.fetch_sub(1, Ordering::AcqRel);
        }
'@
    Set-LarpUniqueText $Source $old.Replace("`r`n","`n") $drop.Replace("`r`n","`n")
}
