from django.db import OperationalError
from django.http import HttpResponse, JsonResponse
from django.urls import path

from .models import Note


def index(request):
    notes = Note.objects.order_by("pk").values_list("text", flat=True)[:20]
    body = "\n".join(["Selfhost Kit notes example", *notes])
    return HttpResponse(body, content_type="text/plain")


def health(request):
    try:
        Note.objects.exists()
    except OperationalError:
        return JsonResponse({"status": "unavailable"}, status=503, headers={"Cache-Control": "no-store"})
    return JsonResponse({"status": "ready"}, headers={"Cache-Control": "no-store"})


urlpatterns = [path("", index), path("health/", health)]
