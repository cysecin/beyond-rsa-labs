-- Lab 6 hospital path: send every image the PACS receives on to the teleradiology reader across the WAN (DICOM TLS).
function OnStoredInstance(instanceId, tags, metadata, origin)
  if origin['RequestOrigin'] ~= 'Lua' then
    SendToModality(instanceId, 'telerad')
  end
end
