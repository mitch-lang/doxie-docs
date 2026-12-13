-- Puts in what Pandoc's Markdown cannot say, which dxd writes in empty spans, or in spans around the code, and what Typst
-- cannot read.

-- Pandoc's Markdown reader starts a list inside a list item at 1.
local function start(list)
  local first = list.content[1] and list.content[1][1]
  if not (first and first.content) then return end
  for index, inline in ipairs(first.content) do
    if inline.t == "Span" and inline.attributes.start and #inline.content == 0 then
      list.start = tonumber(inline.attributes.start)
      first.content:remove(index)
      if #first.content == 0 then list.content[1]:remove(1) end
      return
    end
  end
end

-- Pandoc tells Typst where a list starts only if not at 1, and a list inside it would start there too.
function OrderedList(list)
  start(list)
  if FORMAT == "typst" and list.start == 1 then return { pandoc.RawBlock("typst", "#set enum(start: 1)"), list } end
  return list
end

-- Pandoc's Markdown reader drops the spaces at the ends of code. The span has the code with percent encoding. An empty span
-- keeps two pieces of code or emphasis apart, which Pandoc would read as one.
function Span(span)
  local code = span.attributes.code
  if code then
    return pandoc.Code((code:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)))
  end
  if #span.content == 0 and span.identifier == "" and #span.classes == 0 and #span.attributes == 0 then return {} end
end

-- Typst takes the language of code only up to a character other than a letter, a digit, - or _, and the rest as code, as
-- in c++ or c#. Other formats keep the language, which Pandoc colors.
function CodeBlock(block)
  local language = block.classes[1]
  if FORMAT ~= "typst" or not language then return nil end
  language = language:gsub("#", "sharp"):gsub("%+", "p"):gsub("[^%w_-]", "")
  if language:match("^[%a_]") then block.classes[1] = language else block.classes:remove(1) end
  return block
end
