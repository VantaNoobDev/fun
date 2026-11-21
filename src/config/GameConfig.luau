--!strict
--!native

-- Balance settings --
-- Most gameplay tuning should happen in this file. --

const GameConfig = {
	Economy = table.freeze({
		StartingCoins = 1000,
		CorrectCheckInReward = 15,
		SuccessfulTreatmentReward = 35,
	}),

	Data = table.freeze({
		ProfileStoreIndex = "ObjectAbuse_PlayerData_v1",
		ProfileKeyPrefix = "PLAYER_",
		UseMockInStudio = true,
	}),

	--[[ -- Currently not in use. --
    Dialogue = table.freeze({
		InitializationDelay = 1,
		AutoHideDelay = 3,
		TypewriteDelay = 0.03,
	}),
    ]]
}

return table.freeze(GameConfig)
