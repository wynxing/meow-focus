package httpx

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"
)

type tokenClaims struct {
	UserID int64 `json:"uid"`
	Exp    int64 `json:"exp"`
}

func SignToken(userID int64, secret string, now time.Time, ttl time.Duration) (string, error) {
	if userID <= 0 || secret == "" {
		return "", errors.New("invalid token parameters")
	}
	claims := tokenClaims{
		UserID: userID,
		Exp:    now.Add(ttl).Unix(),
	}
	payload, err := json.Marshal(claims)
	if err != nil {
		return "", err
	}
	encoded := base64.RawURLEncoding.EncodeToString(payload)
	sig := computeHMAC(encoded, secret)
	return encoded + "." + sig, nil
}

func VerifyToken(token, secret string, now time.Time) (int64, error) {
	if secret == "" {
		return 0, errors.New("empty signing secret")
	}
	parts := strings.Split(strings.TrimSpace(token), ".")
	if len(parts) != 2 || parts[0] == "" || parts[1] == "" {
		return 0, errors.New("malformed token")
	}
	expected := computeHMAC(parts[0], secret)
	if !hmac.Equal([]byte(parts[1]), []byte(expected)) {
		return 0, errors.New("invalid signature")
	}
	raw, err := base64.RawURLEncoding.DecodeString(parts[0])
	if err != nil {
		return 0, fmt.Errorf("decode claims: %w", err)
	}
	var claims tokenClaims
	if err := json.Unmarshal(raw, &claims); err != nil {
		return 0, fmt.Errorf("parse claims: %w", err)
	}
	if claims.UserID <= 0 || now.Unix() > claims.Exp {
		return 0, errors.New("token expired or invalid")
	}
	return claims.UserID, nil
}

func computeHMAC(data, secret string) string {
	mac := hmac.New(sha256.New, []byte(secret))
	_, _ = mac.Write([]byte(data))
	return base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
}
