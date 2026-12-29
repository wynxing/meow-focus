package account

import (
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"os"
	"reflect"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/wynxing/meow-focus/server/internal/store"
)

type testStore interface {
	store.Store
	store.AccountStore
}

const testPassword = "a very long synthetic passphrase #1"
const otherPassword = "another synthetic passphrase #2"

func failIf(t *testing.T, e error) {
	t.Helper()
	if e != nil {
		t.Fatal(e)
	}
}
func denied(t *testing.T, e error) {
	t.Helper()
	if e == nil {
		t.Fatal("expected denial")
	}
}
func TestAccountMemory(t *testing.T) { exerciseAccount(t, store.NewMemoryStore()) }
func TestAccountPostgres(t *testing.T) {
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL not set")
	}
	st, e := store.NewPostgresStore(context.Background(), dsn)
	failIf(t, e)
	defer st.Close()
	failIf(t, st.Migrate(context.Background()))
	exerciseAccount(t, st)
}
func exerciseAccount(t *testing.T, st testStore) {
	base := time.Now().UTC().Truncate(time.Second)
	now := base
	svc := New(st, func() time.Time { return now })
	suffix := fmt.Sprintf("%d", time.Now().UnixNano())
	// Build an existing pair with history, inventory and coin balance BEFORE credentials exist.
	a, e := st.LoginOrCreateUser("legacy_a_" + suffix)
	failIf(t, e)
	b, e := st.LoginOrCreateUser("legacy_b_" + suffix)
	failIf(t, e)
	c, cat, e := st.AdoptAndCreateCouple(a.ID, "小猫", "calico")
	failIf(t, e)
	_, _, e = st.PairByInviteCode(b.ID, c.InviteCode)
	failIf(t, e)
	focus, e := st.StartFocus(a.ID, "学习", "countdown", 25)
	failIf(t, e)
	_, _, _, e = st.FinishFocus(a.ID, focus.ID, focus.StartedAt.Add(25*time.Minute))
	failIf(t, e)
	_, _, e = st.BuyShopItem(a.ID, "staple_basic", 1)
	failIf(t, e)
	before, e := st.GetCoupleDashboard(a.ID)
	failIf(t, e)
	inventory, e := st.ListInventory(a.ID)
	failIf(t, e)
	week, e := st.GetFocusWeek(a.ID, focus.StartedAt.Add(25*time.Minute))
	failIf(t, e)

	_, e = svc.Login(a.Nickname, testPassword)
	denied(t, e)
	// Validating ownership happens outside this tool; a new invite is scoped to the original ID.
	first, e := svc.IssueClaim(a.ID)
	failIf(t, e)
	second, e := svc.IssueClaim(a.ID)
	failIf(t, e)
	loginA := "account_a_" + suffix
	_, e = svc.Claim(first.Code, loginA, testPassword)
	denied(t, e)
	_, e = svc.Claim(c.InviteCode, loginA, testPassword)
	denied(t, e)
	_, e = svc.Claim(second.Code, loginA, "short")
	if !errors.Is(e, ErrPasswordPolicy) {
		t.Fatalf("weak password accepted: %v", e)
	}
	// Claim concurrently; exactly one transaction must consume the invitation.
	type result struct {
		en Enrollment
		e  error
	}
	ch := make(chan result, 2)
	var wg sync.WaitGroup
	start := make(chan struct{})
	for i := 0; i < 2; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			<-start
			en, e := svc.Claim(second.Code, loginA, testPassword)
			ch <- result{en, e}
		}()
	}
	close(start)
	wg.Wait()
	close(ch)
	var enrolled Enrollment
	wins := 0
	for r := range ch {
		if r.e == nil {
			wins++
			enrolled = r.en
		} else if !errors.Is(r.e, store.ErrAccountUnavailable) && !errors.Is(r.e, store.ErrAccountConflict) {
			t.Fatalf("unexpected concurrent error: %v", r.e)
		}
	}
	if wins != 1 || enrolled.UserID != a.ID {
		t.Fatalf("claim wins=%d, user_id=%d", wins, enrolled.UserID)
	}
	_, e = svc.IssueClaim(a.ID)
	denied(t, e)

	after, e := st.GetCoupleDashboard(a.ID)
	failIf(t, e)
	afterInv, e := st.ListInventory(a.ID)
	failIf(t, e)
	afterWeek, e := st.GetFocusWeek(a.ID, focus.StartedAt.Add(25*time.Minute))
	failIf(t, e)
	if after.Couple.ID != before.Couple.ID || after.Cat.ID != cat.ID || after.Cat.Exp != before.Cat.Exp || after.Cat.Satiety != before.Cat.Satiety || after.Self != before.Self || after.Partner == nil || before.Partner == nil || *after.Partner != *before.Partner || !reflect.DeepEqual(afterInv, inventory) || !reflect.DeepEqual(afterWeek, week) {
		t.Fatal("claim modified existing business data")
	}

	// Wrong, expired, reissued codes don't grant account authority.
	expired, e := svc.IssueClaim(b.ID)
	failIf(t, e)
	now = base.Add(claimTTL)
	_, e = svc.Claim(expired.Code, "account_b_"+suffix, testPassword)
	denied(t, e)
	now = base.Add(claimTTL + time.Second)
	inviteB, e := svc.IssueClaim(b.ID)
	failIf(t, e)
	_, e = svc.Claim(inviteB.Code, loginA, testPassword)
	if !errors.Is(e, store.ErrAccountConflict) {
		t.Fatalf("duplicate login: %v", e)
	}
	// Failed uniqueness check does not burn the invite.
	loginB := "account_b_" + suffix
	bEn, e := svc.Claim(inviteB.Code, loginB, testPassword)
	failIf(t, e)
	if bEn.UserID != b.ID {
		t.Fatal("wrong owner")
	}
	// Fresh invited user with identical display name MUST get new ID.
	newInvite, e := svc.InviteNew(a.Nickname)
	failIf(t, e)
	if newInvite.UserID == a.ID {
		t.Fatal("nickname collision merged distinct users")
	}
	fresh, e := svc.Claim(newInvite.Code, "new_"+suffix, testPassword)
	failIf(t, e)
	if fresh.UserID != newInvite.UserID {
		t.Fatal("wrong new ID")
	}
	ca, e := st.AccountCredential(loginA)
	failIf(t, e)
	cb, e := st.AccountCredential(loginB)
	failIf(t, e)
	if ca.PasswordHash == cb.PasswordHash || ca.PasswordHash == testPassword || ca.RecoveryDigest == enrolled.RecoveryCode {
		t.Fatal("credential material not securely separated")
	}
	_, e = svc.Login(loginA, otherPassword)
	denied(t, e)
	sa, e := svc.Login(loginA, testPassword)
	failIf(t, e)
	sb, e := svc.Login(loginB, testPassword)
	failIf(t, e)
	uid, id, e := svc.Authenticate(sa.AccessToken)
	failIf(t, e)
	if uid != a.ID || id != sa.ID {
		t.Fatal("session scope mismatch")
	}
	_, _, e = svc.Authenticate(sa.RefreshToken)
	denied(t, e)
	denied(t, st.RevokeAccountSession(b.ID, sa.ID))
	_, _, e = svc.Authenticate(sa.AccessToken)
	failIf(t, e)

	// Expiration is strict at the boundary. Refresh happens once, not twice.
	now = now.Add(accessTTL)
	_, _, e = svc.Authenticate(sa.AccessToken)
	denied(t, e)
	type refreshResult struct {
		s Session
		e error
	}
	rc := make(chan refreshResult, 2)
	for i := 0; i < 2; i++ {
		go func() { r, e := svc.Refresh(sa.RefreshToken); rc <- refreshResult{r, e} }()
	}
	var rotated Session
	wins = 0
	for i := 0; i < 2; i++ {
		r := <-rc
		if r.e == nil {
			wins++
			rotated = r.s
		} else if !errors.Is(r.e, store.ErrAccountUnavailable) {
			t.Fatalf("refresh error: %v", r.e)
		}
	}
	if wins != 1 || rotated.ID != sa.ID || rotated.UserID != a.ID || !rotated.AbsoluteExpiresAt.Equal(sa.AbsoluteExpiresAt) {
		t.Fatal("refresh violated original session")
	}
	_, _, e = svc.Authenticate(sa.AccessToken)
	denied(t, e)
	_, e = svc.Refresh(sa.RefreshToken)
	denied(t, e)
	_, _, e = svc.Authenticate(rotated.AccessToken)
	failIf(t, e)
	// A second device stays signed in when only the first device logs out.
	sa2, e := svc.Login(loginA, testPassword)
	failIf(t, e)
	failIf(t, svc.Logout(rotated.AccessToken))
	_, e = svc.Refresh(rotated.RefreshToken)
	denied(t, e)
	_, _, e = svc.Authenticate(sa2.AccessToken)
	failIf(t, e)
	// Recovery code is single-use and invalidates all of A's sessions, not B's.
	_, e = svc.Recover(loginB, enrolled.RecoveryCode, otherPassword)
	denied(t, e)
	recovered, e := svc.Recover(loginA, enrolled.RecoveryCode, otherPassword)
	failIf(t, e)
	if recovered.UserID != a.ID || recovered.RecoveryCode == enrolled.RecoveryCode {
		t.Fatal("recovery scope wrong")
	}
	_, e = svc.Recover(loginA, enrolled.RecoveryCode, testPassword)
	denied(t, e)
	_, _, e = svc.Authenticate(sa2.AccessToken)
	denied(t, e)
	_, e = svc.Refresh(sa2.RefreshToken)
	denied(t, e)
	_, e = svc.Login(loginA, testPassword)
	denied(t, e)
	anew, e := svc.Login(loginA, otherPassword)
	failIf(t, e)
	bnew, e := svc.Refresh(sb.RefreshToken)
	failIf(t, e)
	if bnew.UserID != b.ID || anew.UserID != a.ID {
		t.Fatal("recovery changed identity")
	}
	// Replacing a recovery code also needs the active owner's password. It
	// revokes every session and the previous single-use recovery code.
	_, e = svc.ChangePassword(bnew.AccessToken, loginA, otherPassword, testPassword)
	denied(t, e)
	_, e = svc.ChangePassword(anew.AccessToken, loginA, testPassword, otherPassword)
	denied(t, e)
	changed, e := svc.ChangePassword(anew.AccessToken, loginA, otherPassword, otherPassword)
	failIf(t, e)
	if changed.UserID != a.ID || changed.RecoveryCode == recovered.RecoveryCode {
		t.Fatal("password reauthorization incorrect")
	}
	_, e = svc.Refresh(anew.RefreshToken)
	denied(t, e)
	_, e = svc.Recover(loginA, recovered.RecoveryCode, testPassword)
	denied(t, e)
	anew, e = svc.Login(loginA, otherPassword)
	failIf(t, e)
	// Idle expiry prevents indefinite sessions, even if their absolute lifetime remains.
	now = now.Add(idleTTL)
	_, e = svc.Refresh(anew.RefreshToken)
	denied(t, e)
	// Continuous renewals may approach but not extend the absolute deadline.
	long, e := svc.Login(loginA, otherPassword)
	failIf(t, e)
	expires := long.AbsoluteExpiresAt
	for i := 0; i < 4; i++ {
		now = now.Add(6 * 24 * time.Hour)
		long, e = svc.Refresh(long.RefreshToken)
		failIf(t, e)
		if !long.AbsoluteExpiresAt.Equal(expires) {
			t.Fatal("extended absolute expiry")
		}
	}
	now = expires
	_, e = svc.Refresh(long.RefreshToken)
	denied(t, e)
}
func TestPasswordHashPolicy(t *testing.T) {
	h, e := makeHash(testPassword)
	failIf(t, e)
	ok, e := verifyHash(testPassword, h)
	failIf(t, e)
	if !ok {
		t.Fatal("valid password not verified")
	}
	ok, e = verifyHash(otherPassword, h)
	failIf(t, e)
	if ok {
		t.Fatal("wrong password verified")
	}
	_, e = makeHash("passwordpassword")
	denied(t, e)
	_, e = verifyHash(testPassword, "argon2id-v19-m9999999-t2-p1$invalid$invalid")
	denied(t, e)
}

func TestMaintainedPasswordBlocklist(t *testing.T) {
	st := store.NewMemoryStore()
	_, e := NewWithBlocklist(st, nil, strings.NewReader("too small"))
	denied(t, e)
	var b strings.Builder
	for i := 0; i < 101; i++ {
		fmt.Fprintf(&b, "synthetic blocked passphrase %d\n", i)
	}
	svc, e := NewWithBlocklist(st, nil, strings.NewReader(b.String()))
	failIf(t, e)
	_, e = svc.hashPassword("synthetic blocked passphrase 55")
	if !errors.Is(e, ErrPasswordPolicy) || PasswordPolicyReason(e) != "common" {
		t.Fatalf("blocklist did not apply: %v", e)
	}
}

func TestPasswordRuleReasonsAndLegacyHashLogin(t *testing.T) {
	for _, tc := range []struct {
		password string
		reason   string
	}{
		{"a1short", "too_short"},
		{strings.Repeat("a", 128) + "1", "too_long"},
		{"76543210", "missing_letter"},
		{"lettersOnly", "missing_digit"},
		{"Password123", "common"},
		{"abcd1234", "common"},
		{"a1\xffabcdef", "invalid_encoding"},
	} {
		e := checkPassword(tc.password)
		if !errors.Is(e, ErrPasswordPolicy) || PasswordPolicyReason(e) != tc.reason {
			t.Fatalf("wrong reason: got %v want %s", e, tc.reason)
		}
	}
	for _, p := range []string{"luna7cat", "a987!猫咪xyz", "a" + strings.Repeat("界", 126) + "9"} {
		failIf(t, checkPassword(p))
	}
	// Legacy passwords did not need a digit. Login verifies old hashes without
	// applying new enrollment rules, so this change must not lock users out.
	legacy := "old synthetic passphrase"
	salt := make([]byte, 16)
	key, e := derive(legacy, salt)
	failIf(t, e)
	hash := hashPrefix + "$" + base64.RawStdEncoding.EncodeToString(salt) + "$" + base64.RawStdEncoding.EncodeToString(key)
	ok, e := verifyHash(legacy, hash)
	failIf(t, e)
	if !ok {
		t.Fatal("legacy password could no longer log in")
	}
}
