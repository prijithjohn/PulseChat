from typing import Literal

from pydantic import BaseModel, Field, SecretStr


class PushDeviceRegistrationRequest(BaseModel):
    token: SecretStr = Field(min_length=32, max_length=4096)
    platform: Literal["android", "ios", "web"]


class PushDeviceUnregistrationRequest(BaseModel):
    token: SecretStr = Field(min_length=32, max_length=4096)


class PushDeviceRegistrationResponse(BaseModel):
    device_id: str
    status: Literal["registered"] = "registered"


class PushDeviceUnregistrationResponse(BaseModel):
    removed: bool
