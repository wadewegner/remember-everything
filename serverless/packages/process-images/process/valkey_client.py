"""
Valkey (Redis-compatible) client for queue operations.
"""

import os
import json
import logging
import redis

logger = logging.getLogger(__name__)


class ValkeyClient:
    """Client for consuming from and managing the Valkey queue."""
    
    def __init__(self, host: str, port: int, password: str, use_tls: bool = True,
                 queue_list: str = "images-to-process", failed_list: str = "images-failed"):
        """
        Initialize Valkey client.
        
        Args:
            host: Valkey server hostname
            port: Valkey server port
            password: Authentication password
            use_tls: Whether to use TLS connection
            queue_list: Name of the main processing queue
            failed_list: Name of the dead letter queue
        """
        self.queue_list = queue_list
        self.failed_list = failed_list
        
        # Create Redis/Valkey connection
        self.client = redis.Redis(
            host=host,
            port=port,
            password=password,
            ssl=use_tls,
            ssl_cert_reqs=None,  # Skip cert validation for managed Valkey
            decode_responses=True
        )
        
        logger.info("Connected to Valkey at %s:%d", host, port)
    
    @classmethod
    def from_env(cls) -> "ValkeyClient":
        """Create client from environment variables."""
        host = os.environ.get('VALKEY_HOST', '')
        port = int(os.environ.get('VALKEY_PORT', '25061'))
        password = os.environ.get('VALKEY_PASSWORD', '')
        use_tls = os.environ.get('VALKEY_TLS', 'true').lower() == 'true'
        queue_list = os.environ.get('VALKEY_QUEUE_LIST', 'images-to-process')
        failed_list = os.environ.get('VALKEY_FAILED_LIST', 'images-failed')
        
        if not host or not password:
            raise ValueError("VALKEY_HOST and VALKEY_PASSWORD must be set")
        
        return cls(host, port, password, use_tls, queue_list, failed_list)
    
    def consume_batch(self, batch_size: int = 6, timeout_seconds: int = 5) -> list:
        """
        Consume up to batch_size messages from the queue.
        
        Uses BRPOP with timeout for blocking consume, then non-blocking
        RPOP for remaining messages in batch.
        
        Args:
            batch_size: Maximum messages to consume
            timeout_seconds: Timeout for blocking pop
        
        Returns:
            List of message dictionaries
        """
        messages = []
        
        # First message: blocking pop with timeout
        result = self.client.brpop([self.queue_list], timeout=timeout_seconds)
        
        if result is None:
            return messages
        
        _, message_json = result
        try:
            message = json.loads(message_json)
            messages.append(message)
        except json.JSONDecodeError:
            logger.warning("Invalid JSON in queue message: %s", message_json)
        
        # Remaining messages: non-blocking
        while len(messages) < batch_size:
            message_json = self.client.rpop(self.queue_list)
            if message_json is None:
                break
            try:
                message = json.loads(message_json)
                messages.append(message)
            except json.JSONDecodeError:
                logger.warning("Invalid JSON in queue message: %s", message_json)
        
        return messages
    
    def requeue(self, message: dict):
        """
        Push a message back to the queue for retry.
        
        Args:
            message: Message dictionary to requeue
        """
        message_json = json.dumps(message)
        self.client.lpush(self.queue_list, message_json)
    
    def dead_letter(self, message: dict, error: str):
        """
        Move a message to the dead letter queue.
        
        Args:
            message: Message dictionary
            error: Error message explaining the failure
        """
        message['error'] = error
        message['dead_lettered_at'] = __import__('datetime').datetime.utcnow().isoformat() + 'Z'
        message_json = json.dumps(message)
        self.client.lpush(self.failed_list, message_json)
    
    def get_queue_depth(self) -> int:
        """Get the number of messages in the main queue."""
        return self.client.llen(self.queue_list)
    
    def get_failed_depth(self) -> int:
        """Get the number of messages in the dead letter queue."""
        return self.client.llen(self.failed_list)

