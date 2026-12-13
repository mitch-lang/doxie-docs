-- Puts in what Pandoc's Markdown cannot say, which dxd writes in empty spans, or in spans around the code.

-- Pandoc's Markdown reader starts a list inside a list item at 1.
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

-- Pandoc's Markdown reader drops the spaces at the ends of code. The span has the code with percent encoding.
function Span(span)
  local code = span.attributes.code
  if code then
    return pandoc.Code((code:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)))
  end
end
