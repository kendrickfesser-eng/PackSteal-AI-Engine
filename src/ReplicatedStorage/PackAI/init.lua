--!strict
-- PackAI/init.lua — bootstrap: one require gives the whole engine
-- require(ReplicatedStorage.PackAI) -> { AI, Config, ... }

local AI = require(script.AIController)
return {
	AI = AI,
	HubUI = require(script.HubUI),
	Config = require(script.Config),
	PackDetector = require(script.PackDetector),
	Observation = require(script.ObservationEngine),
	Decision = require(script.DecisionEngine),
	Navigation = require(script.NavigationController),
	RoutePlanner = require(script.RoutePlanner),
	Traversal = require(script.TraversalAnalyzer),
	Pursuit = require(script.PursuitMonitor),
	Carrying = require(script.CarryingController),
	Acquisition = require(script.AcquisitionController),
	Delivery = require(script.DeliveryController),
	Recovery = require(script.RecoveryManager),
	LearningMemory = require(script.LearningMemory),
	Performance = require(script.PerformanceEvaluator),
	BaseFinder = require(script.BaseFinder),
	Mover = require(script.Mover),
	DeepScan = require(script.DeepScan),
	VulnScan = require(script.VulnScan),
}
