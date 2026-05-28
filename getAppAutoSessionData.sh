#!/bin/bash

# Exit immediately if a command exits with a non-zero status
set -e

# ==================== ARGUMENT VALIDATION ====================
# Check for the minimum required parameters
if [ -z "$1" ] || [ -z "$2" ]; then
    echo "Error: Missing required parameters."
    echo ""
    echo "Usage:   $0 <username> <access_key> [project_name]"
    echo "Example: $0 johndoe_BStack abc123XYZkey 'My App Production Suite'"
    echo ""
    echo "Note: If project_name is omitted, the script will scan all recent projects."
    exit 1
fi

BS_USERNAME="$1"
BS_ACCESS_KEY="$2"
PROJECT_NAME="$3" # Optional parameter

OUTPUT_FILE="browserstack_parameterized_report.csv"
BUILD_LIMIT=100
PROJECT_LIMIT=100
# =============================================================

# Initialize the CSV file with headers
echo "source,build_id,build_name,project_name,session_id,session_name,session_created_at,session_started_at,session_finished_at,session_status,session_duration_sec,os,os_version,device,reason,logs_url,appium_logs_url,video_url,public_url,app_url,app_name,app_version,app_custom_id,analytics_build_status,analytics_passed_count,analytics_failed_count,observability_dashboard_url,analytics_build_tags,smart_tag_flaky_count,smart_tag_always_failing_count,smart_tag_new_failure_count" > "$OUTPUT_FILE"

echo "Step 1: Fetching project directory records..."
PROJECTS_JSON=$(curl -s -u "$BS_USERNAME:$BS_ACCESS_KEY" "https://api-cloud.browserstack.com/app-automate/projects.json")

# Conditional Project Filtering Logic
if [ -n "$PROJECT_NAME" ]; then
    echo "Target project specified: '$PROJECT_NAME'"
    
    # Use jq to isolate the matching project payload explicitly
    PROJECT_IDS=$(echo "$PROJECTS_JSON" | jq -r --arg pname "$PROJECT_NAME" '.[] | select(.name == $pname or .automation_project.name == $pname) | .id // .automation_project.id // empty')
    
    if [ -z "$PROJECT_IDS" ] || [ "$PROJECT_IDS" = "null" ]; then
        echo "Error: Could not find a project matching the name '$PROJECT_NAME'."
        echo "Top available project names found on this account:"
        echo "$PROJECTS_JSON" | jq -r '.[].name // .[].automation_project.name // empty' | sort -u | head -n 15
        exit 1
    fi
else
    echo "No target project name passed. Scanning up to first $PROJECT_LIMIT projects automatically..."
    PROJECT_IDS=$(echo "$PROJECTS_JSON" | jq -r '.[].id // .[].automation_project.id // empty' | head -n "$PROJECT_LIMIT")
fi

PROJECTS_ARRAY=($PROJECT_IDS)
echo "Pipeline execution starting for ${#PROJECTS_ARRAY[@]} target project(s)."
echo "----------------------------------------------------------------------"

# Step 2: Loop through verified Project IDs
for PROJECT_ID in $PROJECT_IDS; do
    echo "Processing Project ID: $PROJECT_ID"
    
    # Retrieve the build collection matching this specific project layer
    PROJECT_DETAILS=$(curl -s -u "$BS_USERNAME:$BS_ACCESS_KEY" "https://api-cloud.browserstack.com/app-automate/projects/${PROJECT_ID}.json")
    
    # Enforce strict local limits on builds processed per project
    BUILD_IDS=$(echo "$PROJECT_DETAILS" | jq -r '.project.builds[].hashed_id // .builds[].hashed_id // empty' | head -n "$BUILD_LIMIT")
    
    if [ -z "$BUILD_IDS" ]; then
        echo "  -> No builds discovered under Project ID: $PROJECT_ID. Skipping."
        continue
    fi
    
    # Step 3: Loop through the capped list of Build IDs
    for BUILD_ID in $BUILD_IDS; do
        echo "   -> Syncing Test Reporting & Analytics metrics for Build: $BUILD_ID"
        
        ANALYTICS_URL="https://api-automation.browserstack.com/ext/v1/builds/${BUILD_ID}"
        ANALYTICS_JSON=$(curl -s -u "$BS_USERNAME:$BS_ACCESS_KEY" "$ANALYTICS_URL")
        
        RA_STATUS=$(echo "$ANALYTICS_JSON" | jq -r '.status // "unknown"')
        RA_PASSED=$(echo "$ANALYTICS_JSON" | jq -r '.status_stats.passed // 0')
        RA_FAILED=$(echo "$ANALYTICS_JSON" | jq -r '.status_stats.failed // 0')
        OBS_URL=$(echo "$ANALYTICS_JSON" | jq -r '.observability_url // ""')
        RA_TAGS=$(echo "$ANALYTICS_JSON" | jq -r '.tags | if type=="array" then join(", ") else "" end')
        
        RA_FLAKY=$(echo "$ANALYTICS_JSON" | jq -r '.smart_tags.is_flaky // 0')
        RA_ALWAYS_FAILING=$(echo "$ANALYTICS_JSON" | jq -r '.smart_tags.is_always_failing // 0')
        RA_NEW_FAILURE=$(echo "$ANALYTICS_JSON" | jq -r '.smart_tags.is_new_failure // 0')

        echo "   -> Extracting underlying infrastructure session data for Build: $BUILD_ID"
        SESSIONS_JSON=$(curl -s -u "$BS_USERNAME:$BS_ACCESS_KEY" "https://api-cloud.browserstack.com/app-automate/builds/${BUILD_ID}/sessions.json")
        
        if [ "$(echo "$SESSIONS_JSON" | jq 'type')" == "\"array\"" ]; then
            
            echo "$SESSIONS_JSON" | jq -r --arg bid "$BUILD_ID" \
                --arg rastat "$RA_STATUS" \
                --arg rpass "$RA_PASSED" \
                --arg rfail "$RA_FAILED" \
                --arg obsurl "$OBS_URL" \
                --arg rtags "$RA_TAGS" \
                --arg rflak "$RA_FLAKY" \
                --arg ralways "$RA_ALWAYS_FAILING" \
                --arg rnew "$RA_NEW_FAILURE" \
                '.[] | .automation_session | [
                (.source // "app-automate"),
                $bid,
                .build_name,
                .project_name,
                .hashed_id,
                .name,
                .created_at,
                .created_at,
                .created_at,
                .status,
                .duration,
                .os,
                .os_version,
                .device,
                .reason,
                .logs,
                (.appium_logs_url // ""),
                .video_url,
                .public_url,
                (.app_details.app_url // ""),
                (.app_details.app_name // ""),
                (.app_details.app_version // ""),
                (.app_details.app_custom_id // ""),
                $rastat,
                $rpass,
                $rfail,
                $obsurl,
                $rtags,
                $rflak,
                $ralways,
                $rnew
            ] | @csv' >> "$OUTPUT_FILE"
            
        else
            echo "      ! Warning: Session tracking payload empty or inaccessible for build $BUILD_ID"
        fi
    done
done

echo "----------------------------------------------------------------------"
echo "Success! Report compilation complete. Data saved to: $OUTPUT_FILE"