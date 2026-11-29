#!/usr/bin/env bats

setup() {
    repo="$BATS_TEST_TMPDIR/repo"
    mkdir -p "$repo" "$BATS_TEST_TMPDIR/bin"
    git init -q "$repo"
    script="$BATS_TEST_DIRNAME/git-setup-signing"
    ssh-keygen -q -t ed25519 -N "" -C "test key" -f "$BATS_TEST_TMPDIR/key"
    export TEST_KEY="$BATS_TEST_TMPDIR/key.pub"
    printf '#!/bin/sh\nif [ "$1" = "-L" ]; then exec /bin/cat "$TEST_KEY"; fi\nexit 1\n' > "$BATS_TEST_TMPDIR/bin/ssh-add"
    chmod +x "$BATS_TEST_TMPDIR/bin/ssh-add"
    export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
    cd "$repo"
}

@test "configures agent key for commit and tag signing" {
    run bash -c 'printf "1\n" | "$1"' _ "$script"
    [ "$status" -eq 0 ]
    [[ "$output" == *"test key"* ]]
    [ "$(git config --local gpg.format)" = ssh ]
    [ "$(git config --local gpg.ssh.allowedSignersFile)" = "$HOME/.ssh/allowed_signers" ]
    [ "$(git config --local user.signingkey)" = "key::$(< "$TEST_KEY")" ]
    [ "$(git config --local commit.gpgsign)" = true ]
    [ "$(git config --local tag.gpgsign)" = true ]
}

@test "removes local settings without an agent" {
    git config --local gpg.format ssh
    git config --local gpg.ssh.allowedSignersFile "$HOME/.ssh/allowed_signers"
    git config --local commit.gpgsign true
    rm "$TEST_KEY"
    run bash -c 'printf "R\n" | "$1"' _ "$script"
    [ "$status" -eq 0 ]
    ! git config --local --get gpg.format
    ! git config --local --get gpg.ssh.allowedSignersFile
    ! git config --local --get commit.gpgsign
}

@test "invalid input leaves configuration unchanged" {
    git config --local gpg.format openpgp
    run bash -c 'printf "9\n" | "$1"' _ "$script"
    [ "$status" -ne 0 ]
    [ "$(git config --local gpg.format)" = openpgp ]
}
