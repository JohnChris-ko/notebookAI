# Makefile for Open Notebook
# This modified version adds a 'start-local' target to run locally without Docker.

# Default ports
FRONTEND_PORT ?= 3000
API_PORT ?= 5055
DB_PORT ?= 8000

# Environment variables
SURREAL_URL ?= ws://127.0.0.1:$(DB_PORT)/rpc
SURREAL_USER ?= root
SURREAL_PASS ?= root
SURREAL_NAMESPACE ?= open_notebook
SURREAL_DATABASE ?= production

# Python and Node.js paths
PYTHON ?= python3
PIP ?= pip3
NODE ?= node
NPM ?= npm


# === Check system dependencies ===
check-deps:
	@echo "🔍 Checking system dependencies..."
	@command -v $(PYTHON) >/dev/null 2>&1 || { echo "❌ Python3 is required but not installed. Please install Python 3.11+"; exit 1; }
	@command -v $(PIP) >/dev/null 2>&1 || { echo "❌ pip3 is required but not installed. Please install pip"; exit 1; }
	@command -v $(NODE) >/dev/null 2>&1 || { echo "❌ Node.js is required but not installed. Please install Node.js"; exit 1; }
	@command -v $(NPM) >/dev/null 2>&1 || { echo "❌ npm is required but not installed. Please install npm"; exit 1; }
	@command -v surreal >/dev/null 2>&1 || { echo "⚠️  SurrealDB is not installed. Please install it from https://surrealdb.com/download"; exit 1; }
	@echo "✅ All dependencies are available"

# === Install Python dependencies ===
install-deps:
	@echo "📦 Installing Python dependencies..."
	@if [ -f "api/requirements_base.txt" ]; then \
		$(PIP) install -r api/requirements_base.txt; \
		echo "✅ Python dependencies installed from api/requirements_base.txt"; \
	else \
		echo "❌ api/requirements_base.txt not found!"; \
		exit 1; \
	fi

install-frontend:
	@echo "📦 Installing frontend dependencies..."
	@if [ ! -d "frontend/node_modules" ]; then \
		echo "⚙️ Running npm install in frontend directory..."; \
		cd frontend && $(NPM) install || { echo "❌ Failed to install frontend dependencies"; exit 1; }; \
		echo "✅ Frontend dependencies installed successfully"; \
	else \
		echo "✅ Frontend dependencies already installed (node_modules exists)"; \
	fi

# === Docker-based start (original) ===
start-all: check-deps
	@echo "🚀 Starting Open Notebook (Database + API + Worker + Frontend) via Docker..."
	docker-compose -f docker-compose.full.yml up --build

stop-all:
	@echo "🛑 Stopping all containers..."
	docker-compose -f docker-compose.full.yml down

# === Local mode (no Docker) ===
start-local: check-deps install-deps install-frontend
	@echo "🚀 Starting Open Notebook locally (SurrealDB + API + Frontend)"
	@echo "📊 Checking if SurrealDB is already running..."
	@if pgrep -f "surreal start" > /dev/null; then \
		echo "⚠️  SurrealDB is already running, skipping start"; \
	else \
		echo "📊 Starting SurrealDB (local memory mode)"; \
		surreal start --log info --user $(SURREAL_USER) --pass $(SURREAL_PASS) memory > /tmp/surreal.log 2>&1 & \
		echo "$$!" > /tmp/surreal.pid; \
		echo "⏳ Waiting for SurrealDB to initialize..."; \
		sleep 5; \
	fi

	@echo "⚙️ Installing frontend dependencies (if needed)..."
	@cd frontend && [ -d "node_modules" ] || $(NPM) install

	@echo "⚙️ Starting API backend on port $(API_PORT)..."
	@cd api && \
	SURREAL_URL=$(SURREAL_URL) \
	SURREAL_USER=$(SURREAL_USER) \
	SURREAL_PASS=$(SURREAL_PASS) \
	SURREAL_NAMESPACE=$(SURREAL_NAMESPACE) \
	SURREAL_DATABASE=$(SURREAL_DATABASE) \
	$(PYTHON) -m uvicorn api.main:app --reload --port $(API_PORT) --host 0.0.0.0 > /tmp/api.log 2>&1 & \
	echo "$$!" > /tmp/api.pid

	@echo "⏳ Waiting for API to initialize..."
	@sleep 3

	@echo "🌐 Starting frontend on port $(FRONTEND_PORT)..."
	@cd frontend && $(NPM) run dev > /tmp/frontend.log 2>&1 & \
	echo "$$!" > /tmp/frontend.pid

	@echo ""
	@echo "🎉 Open Notebook is starting up!"
	@echo "📊 SurrealDB: Running in memory mode"
	@echo "⚙️  API: http://localhost:$(API_PORT)"
	@echo "🌐 Frontend: http://localhost:$(FRONTEND_PORT)"
	@echo "📖 API Docs: http://localhost:$(API_PORT)/docs"
	@echo ""
	@echo "📝 Logs:"
	@echo "  - SurrealDB: tail -f /tmp/surreal.log"
	@echo "  - API: tail -f /tmp/api.log"
	@echo "  - Frontend: tail -f /tmp/frontend.log"
	@echo ""
	@echo "🛑 To stop all services, run: make stop-local"

# === Worker (optional) - Currently disabled due to no Celery setup ===
start-worker:
	@echo "⚠️  Worker functionality is not currently available."
	@echo "   This project doesn't use Celery for background tasks."
	@echo "   Background processing is handled within the API service."

# === Clean up local processes ===
stop-local:
	@echo "🧹 Stopping local processes..."
	@if [ -f /tmp/surreal.pid ]; then \
		echo "📊 Stopping SurrealDB (PID: $$(cat /tmp/surreal.pid))"; \
		kill $$(cat /tmp/surreal.pid) 2>/dev/null || true; \
		rm -f /tmp/surreal.pid; \
	fi
	@if [ -f /tmp/api.pid ]; then \
		echo "⚙️ Stopping API (PID: $$(cat /tmp/api.pid))"; \
		kill $$(cat /tmp/api.pid) 2>/dev/null || true; \
		rm -f /tmp/api.pid; \
	fi
	@if [ -f /tmp/frontend.pid ]; then \
		echo "🌐 Stopping Frontend (PID: $$(cat /tmp/frontend.pid))"; \
		kill $$(cat /tmp/frontend.pid) 2>/dev/null || true; \
		rm -f /tmp/frontend.pid; \
	fi
	@pkill -f "surreal start" 2>/dev/null || true
	@pkill -f "uvicorn.*api.main" 2>/dev/null || true
	@pkill -f "npm.*dev" 2>/dev/null || true
	@echo "✅ All local processes stopped."

# === Status check ===
status:
	@echo "📊 Process Status:"
	@echo "=================="
	@echo -n "SurrealDB: "
	@if pgrep -f "surreal start" > /dev/null; then \
		echo "🟢 Running"; \
	else \
		echo "🔴 Not running"; \
	fi
	@echo -n "API: "
	@if pgrep -f "uvicorn.*api.main" > /dev/null; then \
		echo "🟢 Running"; \
	else \
		echo "🔴 Not running"; \
	fi
	@echo -n "Frontend: "
	@if pgrep -f "npm.*dev" > /dev/null; then \
		echo "🟢 Running"; \
	else \
		echo "🔴 Not running"; \
	fi
	@echo ""
	@echo "🌐 URLs:"
	@echo "  - Frontend: http://localhost:$(FRONTEND_PORT)"
	@echo "  - API: http://localhost:$(API_PORT)"
	@echo "  - API Docs: http://localhost:$(API_PORT)/docs"

# === Utilities ===
logs:
	@echo "📜 Choose log to view:"
	@echo "  1) SurrealDB"
	@echo "  2) API"
	@echo "  3) Frontend"
	@read -p "Enter choice (1-3): " choice; \
	case $$choice in \
		1) tail -f /tmp/surreal.log;; \
		2) tail -f /tmp/api.log;; \
		3) tail -f /tmp/frontend.log;; \
		*) echo "Invalid choice";; \
	esac

logs-all:
	@echo "📜 Showing last 20 lines of all logs..."
	@echo "=== SurrealDB Log ==="
	@tail -n 20 /tmp/surreal.log 2>/dev/null || echo "Log file not found"
	@echo ""
	@echo "=== API Log ==="
	@tail -n 20 /tmp/api.log 2>/dev/null || echo "Log file not found"
	@echo ""
	@echo "=== Frontend Log ==="
	@tail -n 20 /tmp/frontend.log 2>/dev/null || echo "Log file not found"

ps:
	@docker-compose -f docker-compose.full.yml ps

help:
	@echo "Available targets:"
	@echo "  make start-local     → Run locally (no Docker) - RECOMMENDED"
	@echo "  make stop-local      → Kill local processes"
	@echo "  make status          → Check running processes and URLs"
	@echo "  make logs            → Interactive log viewer"
	@echo "  make logs-all        → Show last 20 lines of all logs"
	@echo "  make check-deps      → Verify system dependencies"
	@echo "  make install-deps    → Install Python dependencies"
	@echo "  make start-all       → Run full system via Docker"
	@echo "  make stop-all        → Stop Docker containers"
	@echo "  make start-worker    → (Disabled - no Celery setup)"
	@echo "  make ps              → Show running Docker containers"
	@echo ""
	@echo "🔧 Prerequisites:"
	@echo "  - Python 3.11+ with pip"
	@echo "  - Node.js with npm"
	@echo "  - SurrealDB (https://surrealdb.com/download)"

# Legacy targets for backward compatibility
database:
	docker compose up -d surrealdb

run:
	@echo "⚠️  Warning: Starting frontend only. For full functionality, use 'make start-local'"
	cd frontend && npm run dev

frontend:
	cd frontend && npm run dev

api:
	@echo "⚠️  Use 'make start-local' to run the API with proper setup"
	@echo "   Or run directly: python -m uvicorn api.main:app --reload --port 5055"

worker-start:
	@echo "⚠️  Worker functionality is not currently available."
	@echo "   This project doesn't use Celery for background tasks."

worker-stop:
	@pkill -f "surreal-commands-worker" 2>/dev/null || true

worker: worker-start

worker-restart: worker-stop
	@sleep 2
	@$(MAKE) worker-start

# === Legacy service management ===
start-all-legacy:
	@echo "🚀 Starting Open Notebook (Database + API + Worker + Frontend)..."
	@echo "📊 Starting SurrealDB..."
	@docker compose up -d surrealdb
	@sleep 3
	@echo "🔧 Starting API backend..."
	@uv run run_api.py &
	@sleep 3
	@echo "⚙️ Starting background worker..."
	@uv run --env-file .env surreal-commands-worker --import-modules commands &
	@sleep 2
	@echo "🌐 Starting Next.js frontend..."
	@echo "✅ All services started!"
	@echo "📱 Frontend: http://localhost:3000"
	@echo "🔗 API: http://localhost:5055"
	@echo "📚 API Docs: http://localhost:5055/docs"
	cd frontend && npm run dev

stop-all-legacy:
	@echo "🛑 Stopping all Open Notebook services..."
	@pkill -f "next dev" || true
	@pkill -f "surreal-commands-worker" || true
	@pkill -f "run_api.py" || true
	@pkill -f "uvicorn api.main:app" || true
	@docker compose down
	@echo "✅ All services stopped!"

# === Documentation export ===
export-docs:
	@echo "📚 Exporting documentation..."
	@uv run python scripts/export_docs.py
	@echo "✅ Documentation export complete!"

# === Cleanup ===
clean-cache:
	@echo "🧹 Cleaning cache directories..."
	@find . -name "__pycache__" -type d -exec rm -rf {} + 2>/dev/null || true
	@find . -name ".mypy_cache" -type d -exec rm -rf {} + 2>/dev/null || true
	@find . -name ".ruff_cache" -type d -exec rm -rf {} + 2>/dev/null || true
	@find . -name ".pytest_cache" -type d -exec rm -rf {} + 2>/dev/null || true
	@find . -name "*.pyc" -type f -delete 2>/dev/null || true
	@find . -name "*.pyo" -type f -delete 2>/dev/null || true
	@find . -name "*.pyd" -type f -delete 2>/dev/null || true
	@echo "✅ Cache directories cleaned!"

# === Docker operations (legacy) ===
dev:
	docker compose -f docker-compose.dev.yml up --build 

full:
	docker compose -f docker-compose.full.yml up --build 

lint:
	@echo "⚠️  Linting requires uv. Install with: pip install uv"
	@uv run python -m mypy .

ruff:
	@echo "⚠️  Ruff requires uv. Install with: pip install uv"
	@uv run ruff check . --fix
