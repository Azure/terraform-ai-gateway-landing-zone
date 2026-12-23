variable "owners" {
  description = "Additional owners (object IDs) of the gateway app registration; the identity running the stack is always an owner."
  type        = set(string)
  default     = []
  nullable    = false
}

variable "public_client_redirect_uris" {
  description = "Redirect URIs for approved native gateway clients; Claude Desktop uses http://127.0.0.1/callback."
  type        = set(string)
  default     = []
  nullable    = false
}
