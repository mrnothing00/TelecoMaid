"""Configuration settings"""
from pydantic_settings import BaseSettings
from typing import List

class Settings(BaseSettings):
    google_api_key: str = ""
    api_title: str = "TelcoMaid API"
    api_version: str = "2.0.0"
    cors_origins: List[str] = ["*"]
    dmr_frequency_mhz: float = 400.0
    target_availability: float = 99.997
    speed_of_light: float = 299792458.0
    gee_service_account_key: str = "gee-service-account.json"
    gee_project_id: str = ""
    mapbox_token: str = ""
    pricing_knowledge_base_path: str = "pricing_reference.json"
    
    class Config:
        env_file = ".env"

settings = Settings()
