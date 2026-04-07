#!/bin/bash
# dm-publish.sh - Copies vault to a redacted publish folder
# Run from the root of your Obsidian vault in Git Bash
# Then commit and push manually via GitHub Desktop

DM_PASSWORD="Fornassax"
SOURCE_DIR="$(pwd)"
PUBLISH_DIR="$(dirname "$SOURCE_DIR")/DnD_Obsidian_Published"

hash_name() {
    echo -n "$1" | sha1sum | cut -c1-16
}

encrypt_file() {
    local file="$1"
    local dir hash encrypted_path
    dir="$(dirname "$file")"
    hash="$(hash_name "$file")"
    encrypted_path="${dir}/${hash}.md"

    openssl enc -aes-256-cbc -pbkdf2 -base64 \
        -pass pass:"$DM_PASSWORD" -in "$file" -out "${file}.tmp" 2>/dev/null

    if [[ -f "${file}.tmp" ]]; then
        mv "${file}.tmp" "$encrypted_path"
        [[ "$encrypted_path" != "$file" ]] && rm "$file"
        echo "Encrypted: $file"
    else
        echo "FAILED: $file"
    fi
}

strip_dm_sections() {
    local file="$1"
    local tmp="/tmp/dm_strip_$$.txt"
    local result="/tmp/dm_result_$$.txt"
    : > "$result"
    local hide=0 buffer=""

    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        if [[ "$line" == "%%DM-START%%" ]]; then
            hide=1; buffer=""
        elif [[ "$line" == "%%DM-END%%" ]]; then
            echo "$buffer" > "$tmp"
            encrypted=$(openssl enc -aes-256-cbc -pbkdf2 -base64 \
                -pass pass:"$DM_PASSWORD" -in "$tmp" 2>/dev/null)
            printf "%%%%DM-START%%%%\n%s\n%%%%DM-END%%%%\n" "$encrypted" >> "$result"
            hide=0; buffer=""
        elif [[ $hide -eq 1 ]]; then
            buffer="${buffer}${line}"$'\n'
        else
            echo "$line" >> "$result"
        fi
    done < "$file"

    mv "$result" "$file"
    rm -f "$tmp"
    echo "Stripped sections: $file"
}

is_dm_path() {
    echo "$1" | grep -qE "(^|/)DM-"
}

has_dm_frontmatter() {
    awk '{gsub(/\r/,"")} /^---$/{f=!f; next} f && /^dm: true$/{found=1} END{exit !found}' "$1" 2>/dev/null
}

has_dm_sections() {
    grep -qP "%%DM-START%%\r?$" "$1" 2>/dev/null
}

echo "Copying vault to $PUBLISH_DIR ..."
rm -rf "$PUBLISH_DIR"
cp -r "$SOURCE_DIR" "$PUBLISH_DIR"
cd "$PUBLISH_DIR"
rm -rf ".dm-plaintext-backups"

echo "Encrypting DM files..."
while IFS= read -r -d '' file; do
    file="${file#./}"

    if is_dm_path "$file"; then
        encrypt_file "$file"
        continue
    fi

    if has_dm_frontmatter "$file"; then
        encrypt_file "$file"
        continue
    fi

    if has_dm_sections "$file"; then
        strip_dm_sections "$file"
    fi
done < <(find . -name "*.md" -not -path "./.git/*" -print0)

echo "Renaming DM folders..."
while IFS= read -r -d '' dir; do
    dir="${dir#./}"
    [[ "$dir" == .git* ]] && continue

    if is_dm_path "$dir"; then
        parent="$(dirname "$dir")"
        hash="$(hash_name "$dir")"
        new_path="${parent}/${hash}"
        [[ -d "$dir" ]] && mv "$dir" "$new_path" && echo "Renamed: $dir -> $new_path"
    fi
done < <(find . -mindepth 1 -type d -not -path "./.git/*" -print0 | sort -rz)

echo ""
echo "Done - redacted vault is ready at $PUBLISH_DIR"
echo "Open GitHub Desktop, switch to that folder, review and push when happy."
