package api

import (
	"fmt"
	"net/http"
	"testing"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

func TestStatus(t *testing.T) {
	tests := []struct {
		name string
		err  error
		want int
	}{
		{"nil", nil, http.StatusOK},
		{"missing", pgx.ErrNoRows, http.StatusNotFound},
		{"duplicate", &pgconn.PgError{Code: "23505"}, http.StatusConflict},
		{"duplicate object", &pgconn.PgError{Code: "42710"}, http.StatusConflict},
		{"foreign key", &pgconn.PgError{Code: "23503"}, http.StatusBadRequest},
		{"not null", &pgconn.PgError{Code: "23502"}, http.StatusBadRequest},
		{"other", &pgconn.PgError{Code: "XX000"}, http.StatusInternalServerError},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			err := tt.err
			if err != nil {
				err = fmt.Errorf("wrapped: %w", err)
			}
			if got := status(err); got != tt.want {
				t.Fatalf("status(%v) = %d, want %d", err, got, tt.want)
			}
		})
	}
}
