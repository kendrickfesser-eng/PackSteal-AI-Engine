-- PackAIClient.client.lua — engine entry point (no GUI)
-- Starts the AI engine, exposes control attributes so you can drive the test
-- cycle from the Studio command bar, and prints periodic status.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local PackAI = require(ReplicatedStorage:WaitForChild("PackAI"))
local LP = Players.LocalPlayer

-- Test-runner commands (drive from the command bar):
--   require(game.ReplicatedStorage.PackAI).AI:start()
--   require(game.ReplicatedStorage.PackAI).AI:stop()
--   require(game.ReplicatedStorage.PackAI).AI:resetLearning()
--   require(game.ReplicatedStorage.PackAI).AI:status()
PackAI.AI:start()

-- Status print every 10s (controlled polling; harmless in Studio)
task.spawn(function()
	while true do
		task.wait(10)
		if PackAI.AI.enabled then
			print("[PackAI] " .. PackAI.AI.status())
		end
	end
end)

-- Auto-restart after respawn (engine handles it via Recovery, this just
-- re-arms the loop if it was stopped by death mid-cycle)
LP.CharacterAdded:Connect(function()
	task.wait(1)
	if not PackAI.AI.enabled then
		PackAI.AI:start()
	end
end)

print("[PackAI client] engine running — state: " .. PackAI.AI.state)
