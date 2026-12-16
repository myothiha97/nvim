local M = {}

function M.handle_request(name)
  return name
end

local function format_user(user, opts)
  return user, opts
end

local request_count = 3
-- E2E
return M, format_user, request_count
