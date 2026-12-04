// Package synapse is a minimal client for the parts of the Matrix client API and
// the Synapse Admin API that citadel-cli needs. Standard library only.
//
// It is meant to talk to the server's local admin port (127.0.0.1:8008); the
// Admin API is never reachable from the internet.
package synapse

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"
)

// Client calls Synapse with an access token.
type Client struct {
	BaseURL string
	Token   string
	HTTP    *http.Client
}

// New returns a client for baseURL (e.g. http://127.0.0.1:8008).
func New(baseURL, token string) *Client {
	return &Client{
		BaseURL: strings.TrimRight(baseURL, "/"),
		Token:   token,
		HTTP:    &http.Client{Timeout: 15 * time.Second},
	}
}

// Error is a Matrix error response.
type Error struct {
	Status  int    `json:"-"`
	Code    string `json:"errcode"`
	Message string `json:"error"`
}

func (e *Error) Error() string {
	if e.Code == "" {
		return fmt.Sprintf("HTTP %d: %s", e.Status, e.Message)
	}
	return fmt.Sprintf("HTTP %d %s: %s", e.Status, e.Code, e.Message)
}

func (c *Client) do(ctx context.Context, method, path string, in, out any) error {
	var body io.Reader
	if in != nil {
		b, err := json.Marshal(in)
		if err != nil {
			return err
		}
		body = bytes.NewReader(b)
	}
	req, err := http.NewRequestWithContext(ctx, method, c.BaseURL+path, body)
	if err != nil {
		return err
	}
	if in != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if c.Token != "" {
		req.Header.Set("Authorization", "Bearer "+c.Token)
	}
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
	if err != nil {
		return err
	}
	if resp.StatusCode < 200 || resp.StatusCode > 299 {
		e := &Error{Status: resp.StatusCode}
		if json.Unmarshal(data, e) != nil || e.Code == "" {
			e.Message = strings.TrimSpace(string(data))
		}
		return e
	}
	if out == nil {
		return nil
	}
	return json.Unmarshal(data, out)
}

// LoginResponse is the subset of /login we use.
type LoginResponse struct {
	UserID      string `json:"user_id"`
	AccessToken string `json:"access_token"`
	DeviceID    string `json:"device_id"`
}

// Login exchanges a password for an access token (m.login.password).
func (c *Client) Login(ctx context.Context, user, password, deviceName string) (LoginResponse, error) {
	req := map[string]any{
		"type":                        "m.login.password",
		"identifier":                  map[string]string{"type": "m.id.user", "user": user},
		"password":                    password,
		"initial_device_display_name": deviceName,
	}
	var out LoginResponse
	err := c.do(ctx, http.MethodPost, "/_matrix/client/v3/login", req, &out)
	return out, err
}

// Logout invalidates the client's access token.
func (c *Client) Logout(ctx context.Context) error {
	return c.do(ctx, http.MethodPost, "/_matrix/client/v3/logout", struct{}{}, nil)
}

// WhoAmI returns the user ID that owns the token.
func (c *Client) WhoAmI(ctx context.Context) (string, error) {
	var out struct {
		UserID string `json:"user_id"`
	}
	err := c.do(ctx, http.MethodGet, "/_matrix/client/v3/account/whoami", nil, &out)
	return out.UserID, err
}

// IsAdmin reports whether userID is a Synapse server admin.
func (c *Client) IsAdmin(ctx context.Context, userID string) (bool, error) {
	var out struct {
		Admin bool `json:"admin"`
	}
	err := c.do(ctx, http.MethodGet, "/_synapse/admin/v1/users/"+url.PathEscape(userID)+"/admin", nil, &out)
	return out.Admin, err
}

// RegistrationToken is an invite: Synapse only lets someone register with a valid one.
type RegistrationToken struct {
	Token       string `json:"token"`
	UsesAllowed *int   `json:"uses_allowed"`
	Pending     int    `json:"pending"`
	Completed   int    `json:"completed"`
	ExpiryTime  *int64 `json:"expiry_time"` // ms since epoch
}

// Expiry returns when the token expires, if it does.
func (t RegistrationToken) Expiry() (time.Time, bool) {
	if t.ExpiryTime == nil {
		return time.Time{}, false
	}
	return time.UnixMilli(*t.ExpiryTime), true
}

// CreateRegistrationToken creates an invite. uses <= 0 means unlimited; a zero
// expires means it never expires.
func (c *Client) CreateRegistrationToken(ctx context.Context, uses int, expires time.Time) (RegistrationToken, error) {
	req := map[string]any{"length": 24}
	if uses > 0 {
		req["uses_allowed"] = uses
	}
	if !expires.IsZero() {
		req["expiry_time"] = expires.UnixMilli()
	}
	var out RegistrationToken
	err := c.do(ctx, http.MethodPost, "/_synapse/admin/v1/registration_tokens/new", req, &out)
	return out, err
}

// ListRegistrationTokens lists invites; validOnly hides used-up and expired ones.
func (c *Client) ListRegistrationTokens(ctx context.Context, validOnly bool) ([]RegistrationToken, error) {
	path := "/_synapse/admin/v1/registration_tokens"
	if validOnly {
		path += "?valid=true"
	}
	var out struct {
		Tokens []RegistrationToken `json:"registration_tokens"`
	}
	err := c.do(ctx, http.MethodGet, path, nil, &out)
	return out.Tokens, err
}

// DeleteRegistrationToken revokes an invite.
func (c *Client) DeleteRegistrationToken(ctx context.Context, token string) error {
	return c.do(ctx, http.MethodDelete, "/_synapse/admin/v1/registration_tokens/"+url.PathEscape(token), nil, nil)
}

// User is the subset of the admin user listing we show.
type User struct {
	Name        string `json:"name"`
	DisplayName string `json:"displayname"`
	Admin       bool   `json:"admin"`
	Deactivated bool   `json:"deactivated"`
	Locked      bool   `json:"locked"`
	CreationTS  int64  `json:"creation_ts"` // ms since epoch
}

// ListUsers returns every local account, including deactivated ones.
func (c *Client) ListUsers(ctx context.Context) ([]User, error) {
	var all []User
	from := "0"
	for {
		q := url.Values{"from": {from}, "limit": {"100"}, "guests": {"false"}, "deactivated": {"true"}}
		var page struct {
			Users     []User          `json:"users"`
			NextToken json.RawMessage `json:"next_token"`
		}
		if err := c.do(ctx, http.MethodGet, "/_synapse/admin/v2/users?"+q.Encode(), nil, &page); err != nil {
			return nil, err
		}
		all = append(all, page.Users...)
		// next_token is a string in current Synapse; older versions sent a number.
		next := strings.Trim(string(page.NextToken), `"`)
		if next == "" || next == "null" || len(page.Users) == 0 {
			return all, nil
		}
		from = next
	}
}
