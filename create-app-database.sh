#!/bin/bash

# Script to create a new application database in shared PostgreSQL
# This script creates the database, user, and sets up all necessary permissions
# Usage: ./create-app-database.sh <db_name> <db_user> <db_password>

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Function to print colored output
print_success() {
    echo -e "${GREEN}✓ $1${NC}"
}

print_error() {
    echo -e "${RED}✗ $1${NC}"
}

print_warning() {
    echo -e "${YELLOW}⚠ $1${NC}"
}

print_info() {
    echo -e "${BLUE}ℹ $1${NC}"
}

print_header() {
    echo ""
    echo -e "${BLUE}================================================${NC}"
    echo -e "${BLUE}  $1${NC}"
    echo -e "${BLUE}================================================${NC}"
    echo ""
}

# Check if correct number of arguments
if [ "$#" -ne 3 ]; then
    print_error "Usage: $0 <db_name> <db_user> <db_password>"
    echo ""
    echo "Examples:"
    echo "  $0 kakebeshop_db kakebe_user '89234Uganda123e'"
    echo "  $0 kikubopos_db kikubo_user 'SecurePass123'"
    echo "  $0 myapp_db myapp_user 'MySecretPassword'"
    echo ""
    exit 1
fi

DB_NAME=$1
DB_USER=$2
DB_PASSWORD=$3

print_header "Creating Database: $DB_NAME"

# Validate inputs
if [ -z "$DB_NAME" ] || [ -z "$DB_USER" ] || [ -z "$DB_PASSWORD" ]; then
    print_error "Error: Database name, user, and password cannot be empty"
    exit 1
fi

# Check if shared_postgres_container is running
print_info "Checking if shared PostgreSQL is running..."
if ! docker ps | grep -q shared_postgres_container; then
    print_error "shared_postgres_container is not running"
    echo ""
    echo "Please start shared services first:"
    echo "  cd /opt/shared-services"
    echo "  docker compose -f docker-compose.shared.yml up -d"
    echo ""
    exit 1
fi
print_success "Shared PostgreSQL is running"

# Step 1: Create database and user
print_info "Step 1: Creating database and user..."
docker exec -i shared_postgres_container psql -U shared_user -d shared_db << EOF
-- Create database
CREATE DATABASE $DB_NAME;

-- Create user
CREATE USER $DB_USER WITH PASSWORD '$DB_PASSWORD';

-- Grant all privileges on database
GRANT ALL PRIVILEGES ON DATABASE $DB_NAME TO $DB_USER;
EOF

if [ $? -eq 0 ]; then
    print_success "Database and user created"
else
    print_error "Failed to create database and user"
    exit 1
fi

# Step 2: Set up schema permissions
print_info "Step 2: Setting up schema permissions..."
docker exec -i shared_postgres_container psql -U shared_user -d $DB_NAME << EOF
-- Grant all privileges on database
GRANT ALL PRIVILEGES ON DATABASE $DB_NAME TO $DB_USER;

-- Grant usage and create on public schema
GRANT USAGE, CREATE ON SCHEMA public TO $DB_USER;

-- Grant all privileges on all tables in public schema
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO $DB_USER;

-- Grant all privileges on all sequences in public schema
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO $DB_USER;

-- Grant all privileges on all functions in public schema
GRANT ALL PRIVILEGES ON ALL FUNCTIONS IN SCHEMA public TO $DB_USER;

-- Set default privileges for future tables
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL PRIVILEGES ON TABLES TO $DB_USER;

-- Set default privileges for future sequences
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL PRIVILEGES ON SEQUENCES TO $DB_USER;

-- Set default privileges for future functions
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL PRIVILEGES ON FUNCTIONS TO $DB_USER;

-- Make user the owner of the public schema
ALTER SCHEMA public OWNER TO $DB_USER;
EOF

if [ $? -eq 0 ]; then
    print_success "Schema permissions configured"
else
    print_error "Failed to set schema permissions"
    exit 1
fi

# Step 3: Verify the setup
print_info "Step 3: Verifying database setup..."
docker exec -i shared_postgres_container psql -U shared_user -d postgres << EOF > /tmp/db_verify.txt
-- List database
\l $DB_NAME

-- List user
\du $DB_USER
EOF

if [ $? -eq 0 ]; then
    print_success "Verification complete"
else
    print_warning "Verification had some issues, but database should be functional"
fi

# Step 4: Test connection as the new user
print_info "Step 4: Testing connection as $DB_USER..."
if docker exec -i shared_postgres_container psql -U $DB_USER -d $DB_NAME -c "SELECT 1;" > /dev/null 2>&1; then
    print_success "User can connect to database"
else
    print_warning "User connection test failed, but permissions might still be correct"
fi

# Print summary
print_header "✓ Database Setup Complete!"

echo "Database Details:"
echo "  Database Name: $DB_NAME"
echo "  Username:      $DB_USER"
echo "  Password:      $DB_PASSWORD"
echo "  Host:          shared_postgres (from Docker network)"
echo "  Port:          5432"
echo ""

echo "Django DATABASE Configuration:"
echo "  Add to your .env file:"
echo ""
echo "  POSTGRES_USER=$DB_USER"
echo "  POSTGRES_PASSWORD=$DB_PASSWORD"
echo "  DB_NAME=$DB_NAME"
echo "  PG_HOST=shared_postgres"
echo "  PG_PORT=5432"
echo ""

echo "Django settings.py:"
echo ""
echo "  DATABASES = {"
echo "      'default': {"
echo "          'ENGINE': 'django.db.backends.postgresql',"
echo "          'NAME': config('DB_NAME'),"
echo "          'USER': config('POSTGRES_USER'),"
echo "          'PASSWORD': config('POSTGRES_PASSWORD'),"
echo "          'HOST': config('PG_HOST'),"
echo "          'PORT': config('PG_PORT', default='5432'),"
echo "      }"
echo "  }"
echo ""

echo "PostgreSQL Connection String:"
echo "  postgresql://$DB_USER:$DB_PASSWORD@shared_postgres:5432/$DB_NAME"
echo ""

print_info "You can now use this database in your application!"
print_info "Access PgAdmin at http://localhost:5050 to manage the database"
echo ""