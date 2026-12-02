package main

import (
	"context"
	"fmt"
	"net/http"
	"strings"
)

type UserRepository struct{}

func (r *UserRepository) FindUserByEmail(ctx context.Context, email string) (string, error) {
	return email, nil
}

type UserService struct {
	repository  *UserRepository
	cacheClient string
}

func handleRequest(w http.ResponseWriter, req *http.Request) {}

func main() {
	ctx := context.Background()
	userService := &UserService{repository: &UserRepository{}}
	requestCount := 3
	response, err := userService.repository.FindUserByEmail(ctx, "a@b.c")
	fmt.Println(strings.ToUpper(response), requestCount, err)
	// E2E
}
