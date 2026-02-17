---@diagnostic disable:  lowercase-global
---@type table
hs = hs

--- === WindowLayout ===
---
--- Customize window layouts with preset positions, saved layouts, and per-app rules.
---
--- # Usage
---
--- ```lua
--- local WindowLayout = hs.loadSpoon("WindowLayout")
---
--- -- Configure app rules (optional)
--- WindowLayout.appRules = {
---     ["Slack"] = "rightHalf",
---     ["Mail"] = "leftHalf",
---     ["Safari"] = "maximized",
--- }
---
--- -- Bind hotkeys
--- WindowLayout:bindHotkeys({
---     leftHalf = {{"cmd", "alt"}, "left"},
---     rightHalf = {{"cmd", "alt"}, "right"},
---     topHalf = {{"cmd", "alt"}, "up"},
---     bottomHalf = {{"cmd", "alt"}, "down"},
---     maximize = {{"cmd", "alt"}, "return"},
---     center = {{"cmd", "alt"}, "c"},
---     leftThird = {{"cmd", "alt", "ctrl"}, "left"},
---     centerThird = {{"cmd", "alt", "ctrl"}, "down"},
---     rightThird = {{"cmd", "alt", "ctrl"}, "right"},
---     topLeftQuarter = {{"cmd", "alt", "shift"}, "1"},
---     topRightQuarter = {{"cmd", "alt", "shift"}, "2"},
---     bottomLeftQuarter = {{"cmd", "alt", "shift"}, "3"},
---     bottomRightQuarter = {{"cmd", "alt", "shift"}, "4"},
---     saveLayout = {{"cmd", "alt", "ctrl"}, "s"},
---     restoreLayout = {{"cmd", "alt", "ctrl"}, "r"},
--- })
---
--- WindowLayout:start()
--- ```
---
--- # Preset Layouts
---
--- - `leftHalf`, `rightHalf`, `topHalf`, `bottomHalf`
--- - `leftThird`, `centerThird`, `rightThird`
--- - `leftTwoThirds`, `rightTwoThirds`
--- - `topLeftQuarter`, `topRightQuarter`, `bottomLeftQuarter`, `bottomRightQuarter`
--- - `maximize` - fill the screen
--- - `center` - center window at 70% screen size
--- - `centerSmall` - center window at 50% screen size
---
--- # Saved Layouts
---
--- Save the current window arrangement with `saveLayout` and restore it with `restoreLayout`.
--- Layouts are persisted to disk and survive restarts.
---
--- # App Rules
---
--- Set `WindowLayout.appRules` to automatically position windows when they open.
---
--- # Window Gaps
---
--- Set `WindowLayout.gap` to control the gap (in pixels) between windows and screen edges.
--- Default is 10 pixels. Set to 0 to disable gaps.

local WindowLayout = {}
WindowLayout.__index = WindowLayout

-- Metadata
WindowLayout.name = "WindowLayout"
WindowLayout.version = "1.0"
WindowLayout.author = "Jeff"
WindowLayout.license = "MIT"

-- Logger
WindowLayout.logger = hs.logger.new(WindowLayout.name)

-- Configuration
WindowLayout.appRules = {} -- { ["AppName"] = "layoutName" }
WindowLayout.savedLayoutsPath = hs.spoons.resourcePath("saved_layouts.json")
WindowLayout.gap = 10 -- Gap in pixels between windows and screen edges
WindowLayout.resizeStep = 100 -- Pixels to grow/shrink when using wider/narrower

-- Internal state
WindowLayout._watchers = {}
WindowLayout._appWatcher = nil
WindowLayout._savedLayouts = {}

-- Preset layout definitions (as fractions of screen)
WindowLayout.presets = {
	leftHalf = { x = 0, y = 0, w = 0.5, h = 1 },
	rightHalf = { x = 0.5, y = 0, w = 0.5, h = 1 },
	topHalf = { x = 0, y = 0, w = 1, h = 0.5 },
	bottomHalf = { x = 0, y = 0.5, w = 1, h = 0.5 },

	leftThird = { x = 0, y = 0, w = 1 / 3, h = 1 },
	centerThird = { x = 1 / 3, y = 0, w = 1 / 3, h = 1 },
	rightThird = { x = 2 / 3, y = 0, w = 1 / 3, h = 1 },

	leftTwoThirds = { x = 0, y = 0, w = 2 / 3, h = 1 },
	rightTwoThirds = { x = 1 / 3, y = 0, w = 2 / 3, h = 1 },

	topLeftQuarter = { x = 0, y = 0, w = 0.5, h = 0.5 },
	topRightQuarter = { x = 0.5, y = 0, w = 0.5, h = 0.5 },
	bottomLeftQuarter = { x = 0, y = 0.5, w = 0.5, h = 0.5 },
	bottomRightQuarter = { x = 0.5, y = 0.5, w = 0.5, h = 0.5 },

	maximize = { x = 0, y = 0, w = 1, h = 1 },
	center = { x = 0.05, y = 0.05, w = 0.9, h = 0.9 },
	centerSmall = { x = 0.25, y = 0.25, w = 0.5, h = 0.5 },
}

--- WindowLayout:applyPreset(presetName, window)
--- Method
--- Apply a preset layout to a window
---
--- Parameters:
---  * presetName - string name of the preset (e.g., "leftHalf")
---  * window - (optional) hs.window to apply to, defaults to focused window
---
--- Returns:
---  * The WindowLayout object
function WindowLayout:applyPreset(presetName, window)
	local win = window or hs.window.focusedWindow()
	if not win then
		self.logger.w("No window to apply preset to")
		return self
	end

	local preset = self.presets[presetName]
	if not preset then
		self.logger.w("Unknown preset: " .. tostring(presetName))
		return self
	end

	local screen = win:screen()
	local frame = screen:frame()
	local gap = self.gap

	-- Calculate the usable area (screen minus outer gaps)
	local usableX = frame.x + gap
	local usableY = frame.y + gap
	local usableW = frame.w - (2 * gap)
	local usableH = frame.h - (2 * gap)

	-- Calculate base position and size within usable area
	local baseX = usableX + (usableW * preset.x)
	local baseY = usableY + (usableH * preset.y)
	local baseW = usableW * preset.w
	local baseH = usableH * preset.h

	-- Apply inner gaps between adjacent windows
	-- Add half-gap on edges that are not at screen boundary
	local innerGapX = 0
	local innerGapY = 0
	local innerGapW = 0
	local innerGapH = 0

	-- Left edge: add half-gap if not at left boundary
	if preset.x > 0 then
		innerGapX = gap / 2
		innerGapW = innerGapW + gap / 2
	end
	-- Right edge: subtract half-gap if not at right boundary
	if preset.x + preset.w < 1 then
		innerGapW = innerGapW + gap / 2
	end
	-- Top edge: add half-gap if not at top boundary
	if preset.y > 0 then
		innerGapY = gap / 2
		innerGapH = innerGapH + gap / 2
	end
	-- Bottom edge: subtract half-gap if not at bottom boundary
	if preset.y + preset.h < 1 then
		innerGapH = innerGapH + gap / 2
	end

	local newFrame = {
		x = baseX + innerGapX,
		y = baseY + innerGapY,
		w = baseW - innerGapW,
		h = baseH - innerGapH,
	}

	win:setFrame(newFrame)
	return self
end

--- WindowLayout:wider(window)
--- Method
--- Make a window wider, expanding from the appropriate edge
---
--- Parameters:
---  * window - (optional) hs.window to resize, defaults to focused window
---
--- Returns:
---  * The WindowLayout object
function WindowLayout:wider(window)
	local win = window or hs.window.focusedWindow()
	if not win then
		self.logger.w("No window to resize")
		return self
	end

	local winFrame = win:frame()
	local screen = win:screen()
	local screenFrame = screen:frame()
	local gap = self.gap
	local step = self.resizeStep

	-- Calculate screen bounds with gaps
	local minX = screenFrame.x + gap
	local maxX = screenFrame.x + screenFrame.w - gap

	-- Check proximity to edges (within gap tolerance)
	local atLeftEdge = math.abs(winFrame.x - minX) < (gap + 5)
	local atRightEdge = math.abs((winFrame.x + winFrame.w) - maxX) < (gap + 5)

	local newFrame = {
		x = winFrame.x,
		y = winFrame.y,
		w = winFrame.w,
		h = winFrame.h,
	}

	if atLeftEdge and atRightEdge then
		-- Already at max width, do nothing
		return self
	elseif atRightEdge then
		-- Anchored to right edge: expand left
		newFrame.w = winFrame.w + step
		newFrame.x = winFrame.x - step
		-- Clamp to left edge
		if newFrame.x < minX then
			newFrame.w = newFrame.w - (minX - newFrame.x)
			newFrame.x = minX
		end
	elseif atLeftEdge then
		-- Anchored to left edge: expand right
		newFrame.w = winFrame.w + step
		-- Clamp to right edge
		if newFrame.x + newFrame.w > maxX then
			newFrame.w = maxX - newFrame.x
		end
	else
		-- Not at either edge: expand both directions equally
		newFrame.w = winFrame.w + step
		newFrame.x = winFrame.x - (step / 2)
		-- Clamp to screen bounds
		if newFrame.x < minX then
			newFrame.x = minX
		end
		if newFrame.x + newFrame.w > maxX then
			newFrame.w = maxX - newFrame.x
		end
	end

	win:setFrame(newFrame)
	return self
end

--- WindowLayout:narrower(window)
--- Method
--- Make a window narrower, shrinking from the appropriate edge
---
--- Parameters:
---  * window - (optional) hs.window to resize, defaults to focused window
---
--- Returns:
---  * The WindowLayout object
function WindowLayout:narrower(window)
	local win = window or hs.window.focusedWindow()
	if not win then
		self.logger.w("No window to resize")
		return self
	end

	local winFrame = win:frame()
	local screen = win:screen()
	local screenFrame = screen:frame()
	local gap = self.gap
	local step = self.resizeStep
	local minWidth = 200 -- Minimum window width

	-- Calculate screen bounds with gaps
	local minX = screenFrame.x + gap
	local maxX = screenFrame.x + screenFrame.w - gap

	-- Check proximity to edges (within gap tolerance)
	local atLeftEdge = math.abs(winFrame.x - minX) < (gap + 5)
	local atRightEdge = math.abs((winFrame.x + winFrame.w) - maxX) < (gap + 5)

	local newFrame = {
		x = winFrame.x,
		y = winFrame.y,
		w = winFrame.w,
		h = winFrame.h,
	}

	if newFrame.w - step < minWidth then
		-- Don't shrink below minimum
		return self
	end

	if atLeftEdge and atRightEdge then
		-- At both edges: shrink from both sides equally
		newFrame.w = winFrame.w - step
		newFrame.x = winFrame.x + (step / 2)
	elseif atRightEdge then
		-- Anchored to right edge: shrink from left
		newFrame.w = winFrame.w - step
		newFrame.x = winFrame.x + step
	elseif atLeftEdge then
		-- Anchored to left edge: shrink from right
		newFrame.w = winFrame.w - step
	else
		-- Not at either edge: shrink from both sides equally
		newFrame.w = winFrame.w - step
		newFrame.x = winFrame.x + (step / 2)
	end

	win:setFrame(newFrame)
	return self
end

--- WindowLayout:saveLayout(name)
--- Method
--- Save the current window arrangement
---
--- Parameters:
---  * name - (optional) name for the layout, defaults to "default"
---
--- Returns:
---  * The WindowLayout object
function WindowLayout:saveLayout(name)
	name = name or "default"
	local layout = {}

	for _, win in ipairs(hs.window.allWindows()) do
		if win:isStandard() and win:isVisible() then
			local app = win:application()
			local frame = win:frame()
			local screen = win:screen()

				-- Get space index for this window
			local spaces = hs.spaces.spacesForScreen(screen)
			local windowSpaces = hs.spaces.windowSpaces(win)
			local spaceIndex = nil
			if windowSpaces and #windowSpaces > 0 then
				spaceIndex = hs.fnutils.indexOf(spaces, windowSpaces[1])
			end

			table.insert(layout, {
				appName = app:name(),
				appBundleID = app:bundleID(),
				windowTitle = win:title(),
				frame = {
					x = frame.x,
					y = frame.y,
					w = frame.w,
					h = frame.h,
				},
				screenID = screen:id(),
				screenName = screen:name(),
				spaceIndex = spaceIndex,
			})
		end
	end

	self._savedLayouts[name] = layout
	self:_persistLayouts()

	hs.notify
		.new({
			title = "WindowLayout",
			informativeText = "Saved layout: " .. name .. " (" .. #layout .. " windows)",
		})
		:send()

	return self
end

--- WindowLayout:restoreLayout(name)
--- Method
--- Restore a saved window arrangement
---
--- Parameters:
---  * name - (optional) name of the layout, defaults to "default"
---
--- Returns:
---  * The WindowLayout object
function WindowLayout:restoreLayout(name)
	name = name or "default"
	local layout = self._savedLayouts[name]

	if not layout then
		hs.notify
			.new({
				title = "WindowLayout",
				informativeText = "No saved layout: " .. name,
			})
			:send()
		return self
	end

	local restoredCount = 0

	for _, entry in ipairs(layout) do
		-- Find matching window
		local targetWin = nil

		-- First try to find by bundle ID and title
		local app = hs.application.get(entry.appBundleID)
		if app then
			for _, win in ipairs(app:allWindows()) do
				if win:title() == entry.windowTitle then
					targetWin = win
					break
				end
			end
			-- If no exact title match, use first window
			if not targetWin then
				local windows = app:allWindows()
				if #windows > 0 then
					targetWin = windows[1]
				end
			end
		end

		if targetWin then
			-- Find the screen (prefer by name for multi-monitor setups)
			local targetScreen = nil
			for _, screen in ipairs(hs.screen.allScreens()) do
				if screen:name() == entry.screenName then
					targetScreen = screen
					break
				end
			end

			-- Move to correct space if saved
			if entry.spaceIndex and targetScreen then
				local spaces = hs.spaces.spacesForScreen(targetScreen)
				if spaces and spaces[entry.spaceIndex] then
					hs.spaces.moveWindowToSpace(targetWin, spaces[entry.spaceIndex])
				end
			elseif entry.spaceIndex then
				-- No target screen found, use window's current screen
				local currentScreen = targetWin:screen()
				local spaces = hs.spaces.spacesForScreen(currentScreen)
				if spaces and spaces[entry.spaceIndex] then
					hs.spaces.moveWindowToSpace(targetWin, spaces[entry.spaceIndex])
				end
			end

			if targetScreen then
				-- Move to correct screen first
				targetWin:moveToScreen(targetScreen)
			end

			-- Apply the frame
			targetWin:setFrame(entry.frame)
			restoredCount = restoredCount + 1
		end
	end

	hs.notify
		.new({
			title = "WindowLayout",
			informativeText = "Restored layout: " .. name .. " (" .. restoredCount .. "/" .. #layout .. " windows)",
		})
		:send()

	return self
end

--- WindowLayout:listLayouts()
--- Method
--- Get a list of saved layout names
---
--- Returns:
---  * Table of layout names
function WindowLayout:listLayouts()
	local names = {}
	for name, _ in pairs(self._savedLayouts) do
		table.insert(names, name)
	end
	return names
end

--- WindowLayout:deleteLayout(name)
--- Method
--- Delete a saved layout
---
--- Parameters:
---  * name - name of the layout to delete
---
--- Returns:
---  * The WindowLayout object
function WindowLayout:deleteLayout(name)
	if self._savedLayouts[name] then
		self._savedLayouts[name] = nil
		self:_persistLayouts()
	end
	return self
end

-- Internal: save layouts to disk
function WindowLayout:_persistLayouts()
	local json = hs.json.encode(self._savedLayouts, true)
	local file = io.open(self.savedLayoutsPath, "w")
	if file then
		file:write(json)
		file:close()
	else
		self.logger.e("Failed to save layouts to: " .. self.savedLayoutsPath)
	end
end

-- Internal: load layouts from disk
function WindowLayout:_loadLayouts()
	local file = io.open(self.savedLayoutsPath, "r")
	if file then
		local content = file:read("*all")
		file:close()
		if content and #content > 0 then
			local decoded = hs.json.decode(content)
			if decoded then
				self._savedLayouts = decoded
			end
		end
	end
end

-- Internal: handle new window for app rules
function WindowLayout:_handleNewWindow(win)
	if not win or not win:isStandard() then
		return
	end

	local app = win:application()
	if not app then
		return
	end

	local appName = app:name()
	local rule = self.appRules[appName]

	if rule then
		-- Small delay to let window settle
		hs.timer.doAfter(0.1, function()
			if win:isVisible() then
				self:applyPreset(rule, win)
			end
		end)
	end
end

--- WindowLayout:bindHotkeys(mapping)
--- Method
--- Bind hotkeys for window layout actions
---
--- Parameters:
---  * mapping - A table with action names as keys and hotkey specs as values
---              Each hotkey spec is {modifiers, key}
---
--- Returns:
---  * The WindowLayout object
function WindowLayout:bindHotkeys(mapping)
	local actions = {
		-- Preset layouts
		leftHalf = function()
			self:applyPreset("leftHalf")
		end,
		rightHalf = function()
			self:applyPreset("rightHalf")
		end,
		topHalf = function()
			self:applyPreset("topHalf")
		end,
		bottomHalf = function()
			self:applyPreset("bottomHalf")
		end,
		leftThird = function()
			self:applyPreset("leftThird")
		end,
		centerThird = function()
			self:applyPreset("centerThird")
		end,
		rightThird = function()
			self:applyPreset("rightThird")
		end,
		leftTwoThirds = function()
			self:applyPreset("leftTwoThirds")
		end,
		rightTwoThirds = function()
			self:applyPreset("rightTwoThirds")
		end,
		topLeftQuarter = function()
			self:applyPreset("topLeftQuarter")
		end,
		topRightQuarter = function()
			self:applyPreset("topRightQuarter")
		end,
		bottomLeftQuarter = function()
			self:applyPreset("bottomLeftQuarter")
		end,
		bottomRightQuarter = function()
			self:applyPreset("bottomRightQuarter")
		end,
		maximize = function()
			self:applyPreset("maximize")
		end,
		center = function()
			self:applyPreset("center")
		end,
		centerSmall = function()
			self:applyPreset("centerSmall")
		end,

		-- Resize actions
		wider = function()
			self:wider()
		end,
		narrower = function()
			self:narrower()
		end,

		-- Saved layouts
		saveLayout = function()
			hs.focus()
			local button, layoutName =
				hs.dialog.textPrompt("Save Layout", "Enter a name for this layout:", "default", "Save", "Cancel")
			if button == "Save" and layoutName and #layoutName > 0 then
				self:saveLayout(layoutName)
			end
		end,
		restoreLayout = function()
			local layouts = self:listLayouts()
			if #layouts == 0 then
				hs.notify
					.new({
						title = "WindowLayout",
						informativeText = "No saved layouts",
					})
					:send()
				return
			end
			hs.focus()
			local chooser = hs.chooser.new(function(choice)
				if choice then
					self:restoreLayout(choice.text)
				end
			end)
			local choices = {}
			for _, name in ipairs(layouts) do
				local layout = self._savedLayouts[name]
				table.insert(choices, {
					text = name,
					subText = (#layout or 0) .. " windows",
				})
			end
			chooser:choices(choices)
			chooser:show()
		end,
	}

	for actionName, hotkey in pairs(mapping) do
		local action = actions[actionName]
		if action then
			hs.hotkey.bind(hotkey[1], hotkey[2], action)
		else
			self.logger.w("Unknown action: " .. actionName)
		end
	end

	return self
end

--- WindowLayout:start()
--- Method
--- Start watching for new windows to apply app rules
---
--- Returns:
---  * The WindowLayout object
function WindowLayout:start()
	-- Load saved layouts from disk
	self:_loadLayouts()

	-- Watch for new windows
	self._appWatcher = hs.window.filter
		.new()
		:setDefaultFilter({})
		:setAppFilter("", { allowTitles = 1 })
		:subscribe(hs.window.filter.windowCreated, function(win)
			self:_handleNewWindow(win)
		end)

	self.logger.i("WindowLayout started")
	return self
end

--- WindowLayout:stop()
--- Method
--- Stop watching for new windows
---
--- Returns:
---  * The WindowLayout object
function WindowLayout:stop()
	if self._appWatcher then
		self._appWatcher:unsubscribeAll()
		self._appWatcher = nil
	end

	self.logger.i("WindowLayout stopped")
	return self
end

return WindowLayout
