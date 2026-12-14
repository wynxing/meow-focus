package domain

import "time"

func StageForLevel(level int) int {
	switch {
	case level >= 31:
		return 4
	case level >= 16:
		return 3
	case level >= 6:
		return 2
	default:
		return 1
	}
}

func ExpRequiredForNextLevel(level int) int {
	if level < 1 {
		level = 1
	}
	return level * 30
}

func VisualStatusForSatiety(satiety int) string {
	switch {
	case satiety <= 0:
		return "hiding_box"
	case satiety <= 20:
		return "hungry_alert"
	case satiety < 60:
		return "peckish"
	default:
		return "energetic"
	}
}

func ApplyFeed(cat *Cat, satietyDelta, expDelta, moodDelta int, now time.Time) (applied bool, actualExp int) {
	if cat.Satiety >= MaxSatiety && satietyDelta > 0 {
		return false, 0
	}

	effectiveExp := expDelta
	if cat.Mood >= MoodHappyThreshold {
		effectiveExp = (expDelta * 12) / 10
	}

	cat.Satiety = clamp(cat.Satiety+satietyDelta, 0, MaxSatiety)
	cat.Mood = clamp(cat.Mood+moodDelta, 0, MaxMood)
	cat.Exp += effectiveExp

	for {
		needed := ExpRequiredForNextLevel(cat.Level)
		if cat.Exp < needed {
			cat.NextLevelExp = needed
			break
		}
		cat.Exp -= needed
		cat.Level++
	}
	cat.Stage = StageForLevel(cat.Level)
	cat.VisualStatus = VisualStatusForSatiety(cat.Satiety)
	cat.UpdatedAt = now
	return true, effectiveExp
}

func ApplyNaturalDecay(cat *Cat, now time.Time) bool {
	if cat.VacationModeUntil != nil && now.Before(*cat.VacationModeUntil) {
		cat.LastHungerTickAt = now
		return false
	}

	elapsedHours := int(now.Sub(cat.LastHungerTickAt) / time.Hour)
	if elapsedHours <= 0 {
		return false
	}

	cat.LastHungerTickAt = cat.LastHungerTickAt.Add(time.Duration(elapsedHours) * time.Hour)
	for i := 0; i < elapsedHours; i++ {
		if cat.Satiety > 0 {
			cat.Satiety = clamp(cat.Satiety-SatietyDecayPerHour, 0, MaxSatiety)
		} else {
			cat.Mood = clamp(cat.Mood-MoodDecayWhenZero, 0, MaxMood)
		}
	}
	cat.VisualStatus = VisualStatusForSatiety(cat.Satiety)
	cat.UpdatedAt = now
	return true
}

func CalculateFocusRewards(actualMinutes int, isDualSync bool, dailyCoinMinutesUsed int) (coins int, drain int, countedCoinMinutes int) {
	if actualMinutes <= 0 {
		return 0, 0, 0
	}
	if actualMinutes > MaxFocusMinutesOnce {
		actualMinutes = MaxFocusMinutesOnce
	}

	remainingCap := DailyCoinMinuteCap - dailyCoinMinutesUsed
	if remainingCap < 0 {
		remainingCap = 0
	}
	countedCoinMinutes = actualMinutes
	if countedCoinMinutes > remainingCap {
		countedCoinMinutes = remainingCap
	}

	coins = countedCoinMinutes
	if isDualSync {
		coins = (coins * 3) / 2
	}
	drain = (actualMinutes * FocusSatietyPer25m) / 25
	return coins, drain, countedCoinMinutes
}

func clamp(v, minVal, maxVal int) int {
	if v < minVal {
		return minVal
	}
	if v > maxVal {
		return maxVal
	}
	return v
}
