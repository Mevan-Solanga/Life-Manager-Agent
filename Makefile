.PHONY: web api agent db

web:
	cd services/web && npm run dev

api:
	cd services/api && npm run dev

agent:
	cd services/agent_django && . .venv/Scripts/activate && python manage.py runserver

db:
	@echo "Apply migrations / seeds manually for now."
