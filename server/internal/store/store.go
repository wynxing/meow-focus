package store

import (
	"context"
	"errors"
	"time"

	"github.com/wynxing/meow-focus/server/internal/domain"
)

var (
	ErrNotFound          = errors.New("not found")
	ErrInvalidInput      = errors.New("invalid input")
	ErrUnauthorized      = errors.New("unauthorized: valid login token required")
	ErrAlreadyPaired     = errors.New("couple already paired")
	ErrSelfPair          = errors.New("cannot pair with your own invite code")
	ErrNotPaired         = errors.New("user has no active couple or cat")
	ErrInsufficientCoins = errors.New("insufficient coins")
	ErrInsufficientItem  = errors.New("insufficient inventory item")
	ErrCatAlreadyFull    = errors.New("cat is already full")
	ErrNudgeCooldown     = errors.New("nudge is on cooldown")
	ErrNotCooling        = errors.New("couple is not in unbind cooling period")
	ErrAlreadyOwned      = errors.New("decor item already owned")
	ErrForbidden         = errors.New("forbidden")
	ErrQuietNoteChanged  = errors.New("quiet note board changed")
	ErrFocusRunning      = errors.New("another focus session is running")
	ErrFocusNotDue       = errors.New("focus countdown has not elapsed")
)

type FeedResult struct {
	Cat       domain.Cat        `json:"cat"`
	Log       domain.FeedingLog `json:"log"`
	ActualExp int               `json:"actual_exp"`
	Refunded  bool              `json:"refunded"`
	Message   string            `json:"message"`
}

type PetResult struct {
	Cat         domain.Cat `json:"cat"`
	MoodAdded   int        `json:"mood_added"`
	PetsLeftDay int        `json:"pets_left_today"`
}

type Store interface {
	ObserveCompanion(ctx context.Context, uid int64, now time.Time) (CompanionObservation, error)
	GetQuietNotes(userID int64) (QuietNoteView, error)
	CheckQuietNoteScope(userID, coupleID int64, revision *int64) error
	ApplyQuietNote(userID int64, req QuietNoteCommand, clock func() time.Time) (QuietNoteReceipt, error)
	GetQuietNoteReceipt(userID, coupleID int64, requestID string) (QuietNoteReceipt, error)
	GetSharedGoal(userID int64, now time.Time) (SharedGoalView, error)
	GetSharedGoalReceipt(userID, coupleID int64, requestID string) (SharedGoalReceipt, error)
	ApplySharedGoal(userID int64, req SharedGoalCommand, clock func() time.Time) (SharedGoalReceipt, error)
	ApplyAction(userID int64, req ActionRequest) (ActionReceipt, int64, error)
	GetActionReceipt(userID int64, requestID string) (ActionReceipt, error)
	LoginOrCreateUser(nickname string) (domain.User, error)
	GetUser(userID int64) (domain.User, error)

	AdoptAndCreateCouple(userID int64, catName, breed string) (domain.Couple, domain.Cat, error)
	PairByInviteCode(userID int64, inviteCode string) (domain.Couple, domain.Cat, error)
	RequestUnbind(userID int64, immediate bool) (domain.Couple, error)
	CancelUnbind(userID int64) (domain.Couple, error)
	GetCoupleDashboard(userID int64) (domain.CoupleDashboard, error)
	GetCoupleIDForUser(userID int64) (int64, bool)

	GetCatByUser(userID int64) (domain.Cat, error)
	FeedCat(userID int64, itemID, note string) (FeedResult, error)
	PetCat(userID int64) (PetResult, error)
	NudgePartner(userID int64) (int64, error)
	ToggleVacation(userID int64, enable bool) (domain.Cat, error)

	StartFocus(userID int64, tag, mode string, targetMinutes int) (domain.FocusSession, error)
	StartFocusRecoverable(userID int64, tag, mode string, targetMinutes int, requestID string) (domain.FocusSession, bool, error)
	GetFocusSession(userID, sessionID int64) (domain.FocusSession, error)
	GetFocusByRequest(userID int64, requestID string) (domain.FocusSession, error)
	FinishFocus(userID, sessionID int64, now time.Time) (domain.FocusSession, domain.User, *domain.Cat, error)
	AbortFocus(userID, sessionID int64) (domain.FocusSession, error)
	GetFocusWeek(userID int64, now time.Time) (domain.FocusWeek, error)
	GetFocusWeekIn(userID int64, now time.Time, location *time.Location) (domain.FocusWeek, error)

	ListShopItems() ([]domain.ShopItem, error)
	ListInventory(userID int64) ([]domain.InventoryItem, error)
	BuyShopItem(userID int64, itemID string, quantity int) (domain.User, domain.InventoryItem, error)
	EquipDecor(userID int64, itemID string, equipped bool) (domain.InventoryItem, error)

	TickAllCats(now time.Time) int
}
