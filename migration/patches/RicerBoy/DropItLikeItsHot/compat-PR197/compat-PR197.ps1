# Upstream already normalizes shape keys and device SRV/UAV entry points.
# Normalize the direct mip entry before view_of too. Preserve upstream
# unknown dimensions and existing SRV/MS and console-tail policy.
Edit-LarpSource "$gpu/descriptor.rs" 'fn normalize_placed_desc(unordered:' 'pub(crate) fn normalize_placed_desc(unordered:'
$old = @'
    let (resource, desc) = unsafe { (resource.read_unaligned(), desc.read_unaligned()) };
    view_of(&resource, &desc, slot, false);
'@
$new = @'
    let (resource, desc) = unsafe { (resource.read_unaligned(), desc.read_unaligned()) };
    let resource = crate::resource::placed_desc_key(&resource);
    let desc = crate::descriptor::normalize_placed_desc(false, &desc);
    view_of(&resource, &desc, slot, false);
'@
Edit-LarpSource "$gpu/mips.rs" $old $new
$source = 'f61a37457a3fa3777116da026d520c2f98a3f360'
