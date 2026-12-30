package domain

import "time"

const (
	MaxSatiety          = 100
	MaxMood             = 100
	InitialSatiety      = 80
	InitialMood         = 80
	MoodHappyThreshold  = 80
	SatietyDecayPerHour = 3
	MoodDecayWhenZero   = 5
	FocusSatietyPer25m  = 12
	MaxFocusMinutesOnce = 120
	DailyCoinMinuteCap  = 480
	DualSyncMinOverlap  = 10
	MaxPetsPerDay       = 3
	PetMoodBonus        = 3
	NudgeCooldown       = 6 * time.Hour
	VacationDuration    = 48 * time.Hour
	UnbindCooldown      = 24 * time.Hour
)

var ValidBreeds = map[string]string{
	"orange":            "中华田园橘猫",
	"calico":            "三花猫",
	"ragdoll":           "布偶猫",
	"british_shorthair": "英国短毛猫",
	"siamese":           "暹罗猫",
}

type User struct {
	ID                int64     `json:"id"`
	Nickname          string    `json:"nickname"`
	AvatarURL         string    `json:"avatar_url"`
	Coins             int       `json:"coins"`
	DailyFocusMinutes int       `json:"daily_focus_minutes"`
	DailyCoinMinutes  int       `json:"daily_coin_minutes"`
	DailyCoinDate     string    `json:"daily_coin_date"`
	DailyFeedCount    int       `json:"daily_feed_count"`
	DailyPetCount     int       `json:"daily_pet_count"`
	CreatedAt         time.Time `json:"created_at"`
}

type Couple struct {
	ID                int64      `json:"id"`
	UserAID           int64      `json:"user_a_id"`
	UserBID           *int64     `json:"user_b_id,omitempty"`
	InviteCode        string     `json:"invite_code"`
	Status            string     `json:"status"`
	UnbindRequestedBy *int64     `json:"unbind_requested_by,omitempty"`
	UnbindEffectiveAt *time.Time `json:"unbind_effective_at,omitempty"`
	CreatedAt         time.Time  `json:"created_at"`
}

type Cat struct {
	ID                int64      `json:"id"`
	CoupleID          int64      `json:"couple_id"`
	Name              string     `json:"name"`
	Breed             string     `json:"breed"`
	Stage             int        `json:"stage"`
	Level             int        `json:"level"`
	Exp               int        `json:"exp"`
	NextLevelExp      int        `json:"next_level_exp"`
	Satiety           int        `json:"satiety"`
	Mood              int        `json:"mood"`
	VisualStatus      string     `json:"visual_status"`
	VacationModeUntil *time.Time `json:"vacation_mode_until,omitempty"`
	LastNudgeAt       *time.Time `json:"last_nudge_at,omitempty"`
	LastHungerTickAt  time.Time  `json:"last_hunger_tick_at"`
	UpdatedAt         time.Time  `json:"updated_at"`
}

type FocusSession struct {
	Recoverable   bool       `json:"-"`
	ID            int64      `json:"id"`
	UserID        int64      `json:"user_id"`
	CoupleID      *int64     `json:"couple_id,omitempty"`
	Tag           string     `json:"tag"`
	Mode          string     `json:"mode"`
	TargetMinutes int        `json:"target_minutes"`
	ActualMinutes int        `json:"actual_minutes"`
	IsDualSync    bool       `json:"is_dual_sync"`
	CoinsEarned   int        `json:"coins_earned"`
	SatietyDrain  int        `json:"satiety_drain"`
	Status        string     `json:"status"`
	StartedAt     time.Time  `json:"started_at"`
	EndedAt       *time.Time `json:"ended_at,omitempty"`
}

type ShopItem struct {
	ID           string `json:"id"`
	Category     string `json:"category"`
	Name         string `json:"name"`
	Description  string `json:"description"`
	Price        int    `json:"price"`
	SatietyDelta int    `json:"satiety_delta"`
	ExpDelta     int    `json:"exp_delta"`
	MoodDelta    int    `json:"mood_delta"`
}

type InventoryItem struct {
	CoupleID    int64     `json:"couple_id"`
	ItemID      string    `json:"item_id"`
	ItemName    string    `json:"item_name"`
	Category    string    `json:"category"`
	Quantity    int       `json:"quantity"`
	PurchasedBy *int64    `json:"purchased_by,omitempty"`
	IsEquipped  bool      `json:"is_equipped"`
	UpdatedAt   time.Time `json:"updated_at"`
}

type FeedingLog struct {
	ID           int64     `json:"id"`
	CoupleID     int64     `json:"couple_id"`
	CatID        int64     `json:"cat_id"`
	FedByUserID  int64     `json:"fed_by_user_id"`
	FedByName    string    `json:"fed_by_name"`
	ItemID       string    `json:"item_id"`
	ItemName     string    `json:"item_name"`
	Note         string    `json:"note"`
	SatietyDelta int       `json:"satiety_delta"`
	ExpDelta     int       `json:"exp_delta"`
	CreatedAt    time.Time `json:"created_at"`
}

type PartnerSummary struct {
	UserID            int64  `json:"user_id"`
	Nickname          string `json:"nickname"`
	Coins             int    `json:"coins"`
	TodayFocusMinutes int    `json:"today_focus_minutes"`
	TodayFeedCount    int    `json:"today_feed_count"`
	IsFocusingNow     bool   `json:"is_focusing_now"`
}

type CoupleDashboard struct {
	Couple         Couple          `json:"couple"`
	Cat            Cat             `json:"cat"`
	Self           PartnerSummary  `json:"self"`
	Partner        *PartnerSummary `json:"partner,omitempty"`
	LatestFeed     *FeedingLog     `json:"latest_feed,omitempty"`
	RecentFeeds    []FeedingLog    `json:"recent_feeds"`
	TotalDualSyncs int             `json:"total_dual_syncs"`
	DaysTogether   int             `json:"days_together"`
	CatSurprises   []string        `json:"cat_surprises"`
}
