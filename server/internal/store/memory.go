package store

import (
	"fmt"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"github.com/wynxing/meow-focus/server/internal/domain"
)

type MemoryStore struct {
	mu                 sync.RWMutex
	accountCredentials map[int64]AccountCredential
	accountClaims      map[string]AccountClaim
	accountSessions    map[string]AccountSession
	nextUserID         int64
	nextCoupleID       int64
	nextCatID          int64
	nextFocusID        int64
	nextFeedLogID      int64
	users              map[int64]*domain.User
	couples            map[int64]*domain.Couple
	userCouple         map[int64]int64
	inviteIndex        map[string]int64
	cats               map[int64]*domain.Cat
	focusSessions      map[int64]*domain.FocusSession
	focusRequests      map[focusRequestKey]int64
	actionReceipts     map[focusRequestKey]actionRecord
	noteBoards         map[int64]quietNoteBoard
	notes              map[quietNoteKey]quietNoteRecord
	noteReceipts       map[focusRequestKey]quietNoteReceiptRecord
	sharedGoals        map[int64]SharedGoalView
	goalReceipts       map[focusRequestKey]goalReceiptRecord
	shopCatalog        []domain.ShopItem
	shopIndex          map[string]domain.ShopItem
	inventory          map[int64]map[string]*domain.InventoryItem
	feedingLogs        map[int64][]domain.FeedingLog
	dualSyncCounts     map[int64]int
	catSurprises       map[int64][]string
}

func NewMemoryStore() *MemoryStore {
	catalog := []domain.ShopItem{
		{ID: "staple_basic", Category: "staple", Name: "营养猫粮", Description: "性价比最高的日常口粮", Price: 20, SatietyDelta: 35, ExpDelta: 10, MoodDelta: 0},
		{ID: "staple_can", Category: "staple", Name: "鲜肉主食罐头", Description: "大口吃肉，迅速补饱腹", Price: 45, SatietyDelta: 60, ExpDelta: 25, MoodDelta: 5},
		{ID: "snack_fish", Category: "snack", Name: "冻干小鱼干", Description: "香脆加餐，经验心情双丰收", Price: 50, SatietyDelta: 20, ExpDelta: 35, MoodDelta: 15},
		{ID: "snack_strip", Category: "snack", Name: "诱猫条", Description: "一口满足，触发特别撒娇动作", Price: 80, SatietyDelta: 15, ExpDelta: 50, MoodDelta: 25},
		{ID: "toy_feather", Category: "toy", Name: "羽毛逗猫棒", Description: "摆在小屋里陪猫玩耍解闷", Price: 120, SatietyDelta: 0, ExpDelta: 0, MoodDelta: 10},
		{ID: "decor_sunflower_bed", Category: "decor", Name: "太阳花猫窝", Description: "软乎乎的暖桃色花瓣猫窝", Price: 200},
		{ID: "decor_window", Category: "decor", Name: "晴天落地窗", Description: "让小屋清晨充满斜阳窗光", Price: 500},
		{ID: "decor_starry_wall", Category: "decor", Name: "星空壁纸", Description: "夜晚陪读时亮起温柔星点", Price: 900},
	}
	idx := make(map[string]domain.ShopItem, len(catalog))
	for _, item := range catalog {
		idx[item.ID] = item
	}

	return &MemoryStore{
		nextUserID:         1,
		accountCredentials: make(map[int64]AccountCredential),
		accountClaims:      make(map[string]AccountClaim),
		accountSessions:    make(map[string]AccountSession),
		nextCoupleID:       1,
		nextCatID:          1,
		nextFocusID:        1,
		nextFeedLogID:      1,
		users:              make(map[int64]*domain.User),
		couples:            make(map[int64]*domain.Couple),
		userCouple:         make(map[int64]int64),
		inviteIndex:        make(map[string]int64),
		cats:               make(map[int64]*domain.Cat),
		focusSessions:      make(map[int64]*domain.FocusSession),
		focusRequests:      make(map[focusRequestKey]int64),
		actionReceipts:     make(map[focusRequestKey]actionRecord),
		noteBoards:         make(map[int64]quietNoteBoard),
		notes:              make(map[quietNoteKey]quietNoteRecord),
		noteReceipts:       make(map[focusRequestKey]quietNoteReceiptRecord),
		sharedGoals:        make(map[int64]SharedGoalView),
		goalReceipts:       make(map[focusRequestKey]goalReceiptRecord),
		shopCatalog:        catalog,
		shopIndex:          idx,
		inventory:          make(map[int64]map[string]*domain.InventoryItem),
		feedingLogs:        make(map[int64][]domain.FeedingLog),
		dualSyncCounts:     make(map[int64]int),
		catSurprises:       make(map[int64][]string),
	}
}

func (m *MemoryStore) LoginOrCreateUser(nickname string) (domain.User, error) {
	nickname = strings.TrimSpace(nickname)
	if nickname == "" {
		return domain.User{}, fmt.Errorf("%w: nickname required", ErrInvalidInput)
	}
	m.mu.Lock()
	defer m.mu.Unlock()

	for _, u := range m.users {
		if strings.EqualFold(u.Nickname, nickname) {
			m.ensureDailyResetLocked(u, time.Now().UTC())
			return *u, nil
		}
	}

	now := time.Now().UTC()
	u := &domain.User{
		ID:            m.nextUserID,
		Nickname:      nickname,
		DailyCoinDate: now.Format("2006-01-02"),
		CreatedAt:     now,
	}
	m.nextUserID++
	m.users[u.ID] = u
	return *u, nil
}

func (m *MemoryStore) GetUser(userID int64) (domain.User, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	u, ok := m.users[userID]
	if !ok {
		return domain.User{}, ErrNotFound
	}
	m.ensureDailyResetLocked(u, time.Now().UTC())
	return *u, nil
}

func (m *MemoryStore) AdoptAndCreateCouple(userID int64, catName, breed string) (domain.Couple, domain.Cat, error) {
	catName = strings.TrimSpace(catName)
	if catName == "" {
		return domain.Couple{}, domain.Cat{}, fmt.Errorf("%w: cat name required", ErrInvalidInput)
	}
	if _, ok := domain.ValidBreeds[breed]; !ok {
		return domain.Couple{}, domain.Cat{}, fmt.Errorf("%w: unsupported breed %q", ErrInvalidInput, breed)
	}

	m.mu.Lock()
	defer m.mu.Unlock()

	if _, ok := m.users[userID]; !ok {
		return domain.Couple{}, domain.Cat{}, ErrNotFound
	}
	if cid, ok := m.userCouple[userID]; ok {
		if cp := m.couples[cid]; cp != nil && cp.Status != "archived" {
			return domain.Couple{}, domain.Cat{}, ErrAlreadyPaired
		}
	}

	now := time.Now().UTC()
	code := fmt.Sprintf("MEOW%02d", m.nextCoupleID%100)
	for _, exists := m.inviteIndex[code]; exists; _, exists = m.inviteIndex[code] {
		code = fmt.Sprintf("CAT%03d", (m.nextCoupleID*7+int64(len(m.inviteIndex)))%1000)
	}

	cp := &domain.Couple{
		ID:         m.nextCoupleID,
		UserAID:    userID,
		InviteCode: code,
		Status:     "pending",
		CreatedAt:  now,
	}
	m.nextCoupleID++

	cat := &domain.Cat{
		ID:               m.nextCatID,
		CoupleID:         cp.ID,
		Name:             catName,
		Breed:            breed,
		Stage:            1,
		Level:            1,
		Exp:              0,
		NextLevelExp:     domain.ExpRequiredForNextLevel(1),
		Satiety:          domain.InitialSatiety,
		Mood:             domain.InitialMood,
		VisualStatus:     domain.VisualStatusForSatiety(domain.InitialSatiety),
		LastHungerTickAt: now,
		UpdatedAt:        now,
	}
	m.nextCatID++

	m.couples[cp.ID] = cp
	m.cats[cp.ID] = cat
	m.userCouple[userID] = cp.ID
	m.inviteIndex[code] = cp.ID
	m.inventory[cp.ID] = map[string]*domain.InventoryItem{
		"staple_basic": {
			CoupleID:  cp.ID,
			ItemID:    "staple_basic",
			ItemName:  "营养猫粮",
			Category:  "staple",
			Quantity:  2,
			UpdatedAt: now,
		},
	}

	return *cp, *cat, nil
}

func (m *MemoryStore) PairByInviteCode(userID int64, inviteCode string) (domain.Couple, domain.Cat, error) {
	inviteCode = strings.ToUpper(strings.TrimSpace(inviteCode))
	if inviteCode == "" {
		return domain.Couple{}, domain.Cat{}, fmt.Errorf("%w: invite code required", ErrInvalidInput)
	}

	m.mu.Lock()
	defer m.mu.Unlock()

	if _, ok := m.users[userID]; !ok {
		return domain.Couple{}, domain.Cat{}, ErrNotFound
	}

	coupleID, ok := m.inviteIndex[inviteCode]
	if !ok {
		return domain.Couple{}, domain.Cat{}, ErrNotFound
	}
	cp := m.couples[coupleID]
	if cp == nil {
		return domain.Couple{}, domain.Cat{}, ErrNotFound
	}
	if cp.UserAID == userID {
		return domain.Couple{}, domain.Cat{}, ErrSelfPair
	}
	if cp.Status != "pending" {
		return domain.Couple{}, domain.Cat{}, ErrAlreadyPaired
	}
	if cid, ok := m.userCouple[userID]; ok {
		if existing := m.couples[cid]; existing != nil && existing.Status != "archived" {
			return domain.Couple{}, domain.Cat{}, ErrAlreadyPaired
		}
	}

	cp.UserBID = &userID
	cp.Status = "active"
	m.userCouple[userID] = cp.ID

	return *cp, *m.cats[cp.ID], nil
}

func (m *MemoryStore) RequestUnbind(userID int64, immediate bool) (domain.Couple, error) {
	m.mu.Lock()
	defer m.mu.Unlock()

	cp, _, err := m.activeCoupleLocked(userID)
	if err != nil {
		return domain.Couple{}, err
	}

	now := time.Now().UTC()
	expired := cp.Status == "cooling" && cp.UnbindEffectiveAt != nil && !now.Before(*cp.UnbindEffectiveAt)
	if immediate || expired || (cp.Status == "cooling" && cp.UnbindRequestedBy != nil && *cp.UnbindRequestedBy != userID) {
		m.archiveCoupleLocked(cp)
		return *cp, nil
	}
	if cp.Status == "cooling" {
		return *cp, nil
	}

	effectiveAt := now.Add(domain.UnbindCooldown)
	m.pauseSharedGoalLocked(cp.ID)
	m.disableQuietNotesLocked(cp.ID)
	cp.Status = "cooling"
	cp.UnbindRequestedBy = &userID
	cp.UnbindEffectiveAt = &effectiveAt
	return *cp, nil
}

func (m *MemoryStore) CancelUnbind(userID int64) (domain.Couple, error) {
	m.mu.Lock()
	defer m.mu.Unlock()

	cp, _, err := m.activeCoupleLocked(userID)
	if err != nil {
		return domain.Couple{}, err
	}
	if cp.Status != "cooling" {
		return domain.Couple{}, ErrNotCooling
	}
	now := time.Now().UTC()
	if cp.UnbindEffectiveAt != nil && !now.Before(*cp.UnbindEffectiveAt) {
		m.archiveCoupleLocked(cp)
		return domain.Couple{}, ErrNotCooling
	}
	cp.Status = "active"
	cp.UnbindRequestedBy = nil
	cp.UnbindEffectiveAt = nil
	return *cp, nil
}

func (m *MemoryStore) GetCoupleDashboard(userID int64) (domain.CoupleDashboard, error) {
	m.mu.Lock()
	defer m.mu.Unlock()

	cp, cat, err := m.activeCoupleLocked(userID)
	if err != nil {
		return domain.CoupleDashboard{}, err
	}

	now := time.Now().UTC()
	domain.ApplyNaturalDecay(cat, now)

	selfUser := m.users[userID]
	m.ensureDailyResetLocked(selfUser, now)
	selfSummary := m.buildSummaryLocked(selfUser)

	var partnerSummary *domain.PartnerSummary
	if cp.UserAID == userID && cp.UserBID != nil {
		if p, ok := m.users[*cp.UserBID]; ok {
			m.ensureDailyResetLocked(p, now)
			s := m.buildSummaryLocked(p)
			partnerSummary = &s
		}
	} else if cp.UserBID != nil && *cp.UserBID == userID {
		if p, ok := m.users[cp.UserAID]; ok {
			m.ensureDailyResetLocked(p, now)
			s := m.buildSummaryLocked(p)
			partnerSummary = &s
		}
	}

	logs := m.feedingLogs[cp.ID]
	recent := make([]domain.FeedingLog, 0, 10)
	for i := len(logs) - 1; i >= 0 && len(recent) < 10; i-- {
		recent = append(recent, logs[i])
	}
	var latest *domain.FeedingLog
	if len(recent) > 0 {
		l := recent[0]
		latest = &l
	}

	days := int(now.Sub(cp.CreatedAt)/(24*time.Hour)) + 1
	return domain.CoupleDashboard{
		Couple:         *cp,
		Cat:            *cat,
		Self:           selfSummary,
		Partner:        partnerSummary,
		LatestFeed:     latest,
		RecentFeeds:    recent,
		TotalDualSyncs: m.dualSyncCounts[cp.ID],
		DaysTogether:   days,
		CatSurprises:   m.catSurprisesLocked(*cp, userID),
	}, nil
}

func (m *MemoryStore) GetCoupleIDForUser(userID int64) (int64, bool) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	cid, ok := m.userCouple[userID]
	if !ok {
		return 0, false
	}
	cp := m.couples[cid]
	if cp == nil || cp.Status == "archived" {
		return 0, false
	}
	return cid, true
}

func (m *MemoryStore) GetCatByUser(userID int64) (domain.Cat, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	_, cat, err := m.activeCoupleLocked(userID)
	if err != nil {
		return domain.Cat{}, err
	}
	domain.ApplyNaturalDecay(cat, time.Now().UTC())
	return *cat, nil
}

func (m *MemoryStore) FeedCat(userID int64, itemID, note string) (FeedResult, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.feedCatLocked(userID, itemID, note)
}

func (m *MemoryStore) feedCatLocked(userID int64, itemID, note string) (FeedResult, error) {
	note = strings.TrimSpace(note)
	if utf8.RuneCountInString(note) > 20 {
		runes := []rune(note)
		note = string(runes[:20])
	}

	cp, cat, err := m.activeCoupleLocked(userID)
	if err != nil {
		return FeedResult{}, err
	}

	item, ok := m.shopIndex[itemID]
	if !ok || (item.Category != "staple" && item.Category != "snack") {
		return FeedResult{}, fmt.Errorf("%w: item is not feedable", ErrInvalidInput)
	}

	invEntry := m.inventory[cp.ID][itemID]
	if invEntry == nil || invEntry.Quantity <= 0 {
		return FeedResult{}, ErrInsufficientItem
	}

	now := time.Now().UTC()
	domain.ApplyNaturalDecay(cat, now)

	applied, actualExp := domain.ApplyFeed(cat, item.SatietyDelta, item.ExpDelta, item.MoodDelta, now)
	if !applied {
		return FeedResult{
			Cat:      *cat,
			Refunded: true,
			Message:  "猫猫已经被喂饱啦，食物退回共享背包",
		}, ErrCatAlreadyFull
	}

	invEntry.Quantity--
	invEntry.UpdatedAt = now

	feeder := m.users[userID]
	m.ensureDailyResetLocked(feeder, now)
	feeder.DailyFeedCount++

	feedLog := domain.FeedingLog{
		ID:           m.nextFeedLogID,
		CoupleID:     cp.ID,
		CatID:        cat.ID,
		FedByUserID:  userID,
		FedByName:    feeder.Nickname,
		ItemID:       item.ID,
		ItemName:     item.Name,
		Note:         note,
		SatietyDelta: item.SatietyDelta,
		ExpDelta:     actualExp,
		CreatedAt:    now,
	}
	m.nextFeedLogID++
	m.feedingLogs[cp.ID] = append(m.feedingLogs[cp.ID], feedLog)

	return FeedResult{
		Cat:       *cat,
		Log:       feedLog,
		ActualExp: actualExp,
		Message:   "投喂成功",
	}, nil
}

func (m *MemoryStore) PetCat(userID int64) (PetResult, error) {
	m.mu.Lock()
	defer m.mu.Unlock()

	_, cat, err := m.activeCoupleLocked(userID)
	if err != nil {
		return PetResult{}, err
	}

	now := time.Now().UTC()
	u := m.users[userID]
	m.ensureDailyResetLocked(u, now)

	moodAdded := 0
	if u.DailyPetCount < domain.MaxPetsPerDay {
		u.DailyPetCount++
		moodAdded = domain.PetMoodBonus
		cat.Mood += moodAdded
		if cat.Mood > domain.MaxMood {
			cat.Mood = domain.MaxMood
		}
		cat.UpdatedAt = now
	}
	return PetResult{
		Cat:         *cat,
		MoodAdded:   moodAdded,
		PetsLeftDay: domain.MaxPetsPerDay - u.DailyPetCount,
	}, nil
}

func (m *MemoryStore) NudgePartner(userID int64) (int64, error) {
	m.mu.Lock()
	defer m.mu.Unlock()

	cp, cat, err := m.activeCoupleLocked(userID)
	if err != nil {
		return 0, err
	}
	now := time.Now().UTC()
	if cat.LastNudgeAt != nil && now.Sub(*cat.LastNudgeAt) < domain.NudgeCooldown {
		return 0, ErrNudgeCooldown
	}
	cat.LastNudgeAt = &now
	return cp.ID, nil
}

func (m *MemoryStore) ToggleVacation(userID int64, enable bool) (domain.Cat, error) {
	m.mu.Lock()
	defer m.mu.Unlock()

	_, cat, err := m.activeCoupleLocked(userID)
	if err != nil {
		return domain.Cat{}, err
	}

	now := time.Now().UTC()
	if enable {
		until := now.Add(domain.VacationDuration)
		cat.VacationModeUntil = &until
	} else {
		cat.VacationModeUntil = nil
		cat.LastHungerTickAt = now
	}
	cat.UpdatedAt = now
	return *cat, nil
}

func (m *MemoryStore) StartFocus(userID int64, tag, mode string, targetMinutes int) (domain.FocusSession, error) {
	sess, _, err := m.startFocus(userID, tag, mode, targetMinutes, "")
	return sess, err
}

func (m *MemoryStore) StartFocusRecoverable(userID int64, tag, mode string, targetMinutes int, requestID string) (domain.FocusSession, bool, error) {
	if !validFocusRequestID(requestID) {
		return domain.FocusSession{}, false, ErrInvalidInput
	}
	return m.startFocus(userID, tag, mode, targetMinutes, requestID)
}

func (m *MemoryStore) startFocus(userID int64, tag, mode string, targetMinutes int, requestID string) (domain.FocusSession, bool, error) {
	if targetMinutes < 10 || targetMinutes > domain.MaxFocusMinutesOnce {
		return domain.FocusSession{}, false, fmt.Errorf("%w: target minutes must be between 10 and 120", ErrInvalidInput)
	}
	if mode != "countdown" && mode != "stopwatch" {
		mode = "countdown"
	}
	if strings.TrimSpace(tag) == "" {
		tag = "学习"
	}

	m.mu.Lock()
	defer m.mu.Unlock()

	if _, ok := m.users[userID]; !ok {
		return domain.FocusSession{}, false, ErrNotFound
	}

	key := focusRequestKey{userID, requestID}
	if requestID != "" {
		if id, ok := m.focusRequests[key]; ok {
			sess := *m.focusSessions[id]
			if !sameFocusRequest(sess, tag, mode, targetMinutes) {
				return domain.FocusSession{}, false, ErrInvalidInput
			}
			return sess, false, nil
		}
	}
	var couplePtr *int64
	if cid, ok := m.userCouple[userID]; ok {
		if cp := m.couples[cid]; cp != nil && cp.Status != "archived" {
			couplePtr = &cid
		}
	}

	now := time.Now().UTC()
	for _, prev := range m.focusSessions {
		if prev.UserID == userID && prev.Status == "running" {
			if requestID != "" {
				return domain.FocusSession{}, false, ErrFocusRunning
			}
			prev.Status = "aborted"
			prev.EndedAt = &now
		}
	}

	sess := &domain.FocusSession{
		Recoverable:   requestID != "",
		ID:            m.nextFocusID,
		UserID:        userID,
		CoupleID:      couplePtr,
		Tag:           tag,
		Mode:          mode,
		TargetMinutes: targetMinutes,
		Status:        "running",
		StartedAt:     now,
	}
	m.nextFocusID++
	m.focusSessions[sess.ID] = sess
	if requestID != "" {
		m.focusRequests[key] = sess.ID
	}
	return *sess, true, nil
}

func (m *MemoryStore) GetFocusSession(userID, sessionID int64) (domain.FocusSession, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	sess, ok := m.focusSessions[sessionID]
	if !ok || sess.UserID != userID {
		return domain.FocusSession{}, ErrNotFound
	}
	return *sess, nil
}

func (m *MemoryStore) GetFocusByRequest(userID int64, requestID string) (domain.FocusSession, error) {
	if !validFocusRequestID(requestID) {
		return domain.FocusSession{}, ErrInvalidInput
	}
	m.mu.RLock()
	defer m.mu.RUnlock()
	id, ok := m.focusRequests[focusRequestKey{userID, requestID}]
	if !ok {
		return domain.FocusSession{}, ErrNotFound
	}
	return *m.focusSessions[id], nil
}

func (m *MemoryStore) FinishFocus(userID, sessionID int64, now time.Time) (domain.FocusSession, domain.User, *domain.Cat, error) {
	m.mu.Lock()
	defer m.mu.Unlock()

	sess, ok := m.focusSessions[sessionID]
	if !ok {
		return domain.FocusSession{}, domain.User{}, nil, ErrNotFound
	}
	if sess.UserID != userID {
		return domain.FocusSession{}, domain.User{}, nil, ErrForbidden
	}
	if sess.Status != "running" {
		return domain.FocusSession{}, domain.User{}, nil, fmt.Errorf("%w: session already finalized", ErrInvalidInput)
	}

	if sess.Recoverable && sess.Mode == "countdown" && now.Before(sess.StartedAt.Add(time.Duration(sess.TargetMinutes)*time.Minute)) {
		return domain.FocusSession{}, domain.User{}, nil, ErrFocusNotDue
	}
	actualMinutes := domain.EffectiveFocusMinutes(*sess, now)

	isDualSync := m.hasDualSyncOverlapLocked(sess, now)
	u := m.users[userID]
	m.ensureDailyResetLocked(u, now)

	coins, drain, countedMin := domain.CalculateFocusRewards(actualMinutes, isDualSync, u.DailyCoinMinutes)
	u.Coins += coins
	u.DailyFocusMinutes += actualMinutes
	u.DailyCoinMinutes += countedMin

	sess.ActualMinutes = actualMinutes
	sess.IsDualSync = isDualSync
	sess.CoinsEarned = coins
	sess.SatietyDrain = drain
	sess.Status = "completed"
	sess.EndedAt = &now
	m.unlockCatSurpriseLocked(*sess, now)

	var updatedCat *domain.Cat
	if sess.CoupleID != nil {
		if isDualSync {
			m.dualSyncCounts[*sess.CoupleID]++
		}
		if cat := m.cats[*sess.CoupleID]; cat != nil {
			domain.ApplyNaturalDecay(cat, now)
			cat.Satiety -= drain
			if cat.Satiety < 0 {
				cat.Satiety = 0
			}
			cat.VisualStatus = domain.VisualStatusForSatiety(cat.Satiety)
			cat.UpdatedAt = now
			copyCat := *cat
			updatedCat = &copyCat
		}
	}

	return *sess, *u, updatedCat, nil
}

func (m *MemoryStore) AbortFocus(userID, sessionID int64) (domain.FocusSession, error) {
	m.mu.Lock()
	defer m.mu.Unlock()

	sess, ok := m.focusSessions[sessionID]
	if !ok {
		return domain.FocusSession{}, ErrNotFound
	}
	if sess.UserID != userID {
		return domain.FocusSession{}, ErrForbidden
	}
	// Cancellation may be retried after a lost response, but must never
	// overwrite a completed settlement or the original cancellation time.
	if sess.Status == "aborted" {
		return *sess, nil
	}
	if sess.Status != "running" {
		return domain.FocusSession{}, fmt.Errorf("%w: session already finalized", ErrInvalidInput)
	}
	now := time.Now().UTC()
	sess.Status = "aborted"
	sess.EndedAt = &now
	return *sess, nil
}

func (m *MemoryStore) ListShopItems() ([]domain.ShopItem, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	out := make([]domain.ShopItem, len(m.shopCatalog))
	copy(out, m.shopCatalog)
	return out, nil
}

func (m *MemoryStore) ListInventory(userID int64) ([]domain.InventoryItem, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	cp, _, err := m.activeCoupleLocked(userID)
	if err != nil {
		return nil, err
	}
	inv := m.inventory[cp.ID]
	out := make([]domain.InventoryItem, 0, len(inv))
	for _, entry := range inv {
		out = append(out, *entry)
	}
	return out, nil
}

func (m *MemoryStore) BuyShopItem(userID int64, itemID string, quantity int) (domain.User, domain.InventoryItem, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.buyShopItemLocked(userID, itemID, quantity)
}

func (m *MemoryStore) buyShopItemLocked(userID int64, itemID string, quantity int) (domain.User, domain.InventoryItem, error) {
	if quantity <= 0 {
		quantity = 1
	}

	cp, _, err := m.activeCoupleLocked(userID)
	if err != nil {
		return domain.User{}, domain.InventoryItem{}, err
	}
	item, ok := m.shopIndex[itemID]
	if !ok {
		return domain.User{}, domain.InventoryItem{}, ErrNotFound
	}

	u := m.users[userID]
	isUnique := item.Category == "decor" || item.Category == "toy"
	invMap := m.inventory[cp.ID]
	entry := invMap[itemID]
	if isUnique {
		if entry != nil && entry.Quantity > 0 {
			return domain.User{}, domain.InventoryItem{}, ErrAlreadyOwned
		}
		quantity = 1
	}
	// Compare quantity before multiplication so an oversized request cannot
	// overflow the integer cost and turn a purchase into a coin credit.
	if quantity > u.Coins/item.Price {
		return domain.User{}, domain.InventoryItem{}, ErrInsufficientCoins
	}
	totalCost := item.Price * quantity

	now := time.Now().UTC()
	u.Coins -= totalCost

	if entry == nil {
		entry = &domain.InventoryItem{
			CoupleID:    cp.ID,
			ItemID:      item.ID,
			ItemName:    item.Name,
			Category:    item.Category,
			PurchasedBy: &userID,
			IsEquipped:  isUnique,
		}
		invMap[itemID] = entry
	}
	entry.Quantity += quantity
	entry.PurchasedBy = &userID
	entry.UpdatedAt = now

	return *u, *entry, nil
}

func (m *MemoryStore) EquipDecor(userID int64, itemID string, equipped bool) (domain.InventoryItem, error) {
	m.mu.Lock()
	defer m.mu.Unlock()

	cp, _, err := m.activeCoupleLocked(userID)
	if err != nil {
		return domain.InventoryItem{}, err
	}
	entry := m.inventory[cp.ID][itemID]
	if entry == nil || entry.Quantity <= 0 || (entry.Category != "decor" && entry.Category != "toy") {
		return domain.InventoryItem{}, ErrNotFound
	}
	entry.IsEquipped = equipped
	entry.UpdatedAt = time.Now().UTC()
	return *entry, nil
}

func (m *MemoryStore) TickAllCats(now time.Time) int {
	m.mu.Lock()
	defer m.mu.Unlock()

	count := 0
	for _, cp := range m.couples {
		if cp.Status == "cooling" && cp.UnbindEffectiveAt != nil && !now.Before(*cp.UnbindEffectiveAt) {
			m.archiveCoupleLocked(cp)
		}
		if cp.Status == "archived" {
			continue
		}
		if cat := m.cats[cp.ID]; cat != nil {
			if domain.ApplyNaturalDecay(cat, now) {
				count++
			}
		}
	}
	return count
}

func (m *MemoryStore) activeCoupleLocked(userID int64) (*domain.Couple, *domain.Cat, error) {
	cid, ok := m.userCouple[userID]
	if !ok {
		return nil, nil, ErrNotPaired
	}
	cp := m.couples[cid]
	if cp == nil || cp.Status == "archived" {
		return nil, nil, ErrNotPaired
	}
	return cp, m.cats[cp.ID], nil
}

func (m *MemoryStore) archiveCoupleLocked(cp *domain.Couple) {
	m.pauseSharedGoalLocked(cp.ID)
	m.disableQuietNotesLocked(cp.ID)
	cp.Status = "archived"
	delete(m.inviteIndex, cp.InviteCode)
	delete(m.userCouple, cp.UserAID)
	if cp.UserBID != nil {
		delete(m.userCouple, *cp.UserBID)
	}
}

func (m *MemoryStore) ensureDailyResetLocked(u *domain.User, now time.Time) {
	today := now.Format("2006-01-02")
	if u.DailyCoinDate != today {
		u.DailyCoinDate = today
		u.DailyFocusMinutes = 0
		u.DailyCoinMinutes = 0
		u.DailyFeedCount = 0
		u.DailyPetCount = 0
	}
}

func (m *MemoryStore) buildSummaryLocked(u *domain.User) domain.PartnerSummary {
	focusing := false
	for _, s := range m.focusSessions {
		if s.UserID == u.ID && s.Status == "running" {
			focusing = true
			break
		}
	}
	return domain.PartnerSummary{
		UserID:            u.ID,
		Nickname:          u.Nickname,
		Coins:             u.Coins,
		TodayFocusMinutes: u.DailyFocusMinutes,
		TodayFeedCount:    u.DailyFeedCount,
		IsFocusingNow:     focusing,
	}
}

func (m *MemoryStore) hasDualSyncOverlapLocked(sess *domain.FocusSession, finishTime time.Time) bool {
	if sess.CoupleID == nil {
		return false
	}
	for _, other := range m.focusSessions {
		if other.ID == sess.ID || other.UserID == sess.UserID || other.CoupleID == nil || *other.CoupleID != *sess.CoupleID {
			continue
		}
		if domain.HasEffectiveFocusOverlap(*sess, *other, finishTime) {
			return true
		}
	}
	return false
}
