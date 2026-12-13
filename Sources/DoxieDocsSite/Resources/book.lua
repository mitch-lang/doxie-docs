-- Pandoc's Markdown reader starts a list inside a list item at 1. dxd writes where such a list starts in an empty span in
-- its first item, and this puts it there.
function OrderedList(list)
  local first = list.content[1] and list.content[1][1]
  if not (first and first.content) then return nil end
  for index, inline in ipairs(first.content) do
    if inline.t == "Span" and inline.attributes.start and #inline.content == 0 then
      list.start = tonumber(inline.attributes.start)
      first.content:remove(index)
      if #first.content == 0 then list.content[1]:remove(1) end
      return list
    end
  end
end
